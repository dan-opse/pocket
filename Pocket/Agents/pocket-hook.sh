#!/bin/bash
# Pocket's hook. Coding agents run this when something happens, and it notes the
# new state in ~/.pocket/sessions/<agent>-<session id>.json for the app to show.
#
# Usage: pocket-hook.sh <agent> <state>      (the event's JSON arrives on stdin)
# States: working, needs_approval, done, failed, idle, or remove to delete the note.
#
# It saves only the state, folder, tool name, process id and time. Prompts, commands
# and file contents are never saved. It prints nothing and always exits 0, because
# agents read a hook's output and exit code as instructions.

exec >/dev/null 2>&1
trap 'exit 0' HUP INT TERM
export PATH=/usr/bin:/bin LC_ALL=C
umask 077

kind=$1
state=$2
folder_of_notes="$HOME/.pocket/sessions"

# Prints one text value from the event, or nothing. plutil ships with macOS and reads JSON.
field() {
    local value
    value=$(printf '%s' "$event" | plutil -extract "$1" raw -expect string -o - -) && printf '%s' "$value"
}

# Prints the agent's process id: the nearest parent that isn't just a shell running us.
agent_pid() {
    local pid=$PPID parent name
    for _ in 1 2 3 4; do
        read -r parent name < <(ps -o ppid=,comm= -p "$pid")
        case "${name##*/}" in
            sh | -sh | bash | -bash | zsh | -zsh | dash | fish) pid=$parent ;;
            *) break ;;
        esac
    done
    printf '%s' "$pid"
}

# Makes text safe to sit between quotes in JSON.
escaped() {
    local text=${1//[[:cntrl:]]/}
    text=${text//\\/\\\\}
    printf '%s' "${text//\"/\\\"}"
}

save_note() {
    local folder tool temporary="$folder_of_notes/.$name.$$"
    folder=$(field cwd)
    [ -n "$folder" ] || folder=$(field workspace_roots.0) # Cursor
    case "$state" in
        working | needs_approval) tool=$(field tool_name) ;;
    esac
    tool=${tool//[^A-Za-z0-9 ._:-]/_}

    mkdir -p "$folder_of_notes"
    # Written aside, then renamed, so the app never reads half a file.
    printf '{"state":"%s","folder":"%s","detail":"%s","pid":%d,"updated":%d}\n' \
        "$state" "$(escaped "$folder")" "${tool:0:80}" "$(agent_pid)" "$(date +%s)" > "$temporary" &&
        mv -f "$temporary" "$folder_of_notes/$name.json" || rm -f "$temporary"
}

main() {
    case "$kind" in claude | codex | gemini | grok | cursor | opencode) ;; *) return ;; esac
    case "$state" in working | needs_approval | done | failed | idle | remove) ;; *) return ;; esac
    [ -t 0 ] && return # Run by hand, so there is no event to read.
    event=$(cat)

    # Grok also runs the hooks in Claude's and Cursor's settings. Those are still Grok.
    [ -n "$GROK_HOOK_EVENT" ] && kind=grok

    local id
    id=$(field session_id)
    [ -n "$id" ] || id=$(field conversation_id) # Cursor
    [ -n "$id" ] || return
    id=${id//[^A-Za-z0-9_-]/_}
    name="$kind-${id:0:100}"

    # A helper agent finishing doesn't mean the main one has.
    case "$state" in
        done | failed | idle | remove)
            [ -n "$(field agent_id)$(field subagentType)" ] && return ;;
    esac

    # Cursor has one stop event and says in it how the turn went.
    if [ "$kind" = cursor ] && [ "$state" = done ]; then
        case "$(field status)" in error) state=failed ;; aborted) state=idle ;; esac
    fi

    if [ "$state" = remove ]; then rm -f "$folder_of_notes/$name.json"; else save_note; fi
}

main "$@"
exit 0
