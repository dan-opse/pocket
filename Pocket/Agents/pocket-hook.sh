#!/bin/bash
# Pocket's hook. Coding agents run this when something happens, and it notes the
# new state in ~/.pocket/sessions/<agent>-<session id>.json for the app to show.
#
# Usage: pocket-hook.sh <agent> <state>      (the event's JSON arrives on stdin)
# States: working, needs_approval, done, failed, idle, or remove to delete the note.
#
# It saves only the state, folder, tool name, helper agent id, process id and time. Prompts, commands
# and file contents are never saved. It prints nothing and always exits 0, because
# agents read a hook's output and exit code as instructions.

exec >/dev/null 2>&1
trap 'exit 0' HUP INT TERM
export PATH=/usr/bin:/bin LC_ALL=C
umask 077

kind=$1
state=$2
folder_of_notes="$HOME/.pocket/sessions"

# Prints one text value from the event, or from other JSON if given, or nothing.
# plutil ships with macOS and reads JSON.
field() {
    local value
    value=$(printf '%s' "${2:-$event}" | plutil -extract "$1" raw -expect string -o - -) && printf '%s' "$value"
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

# True if the note should stay as it is. That is when it says the agent needs you and this
# event doesn't show you have answered. Several tools and helper agents can run at once, and
# the others carry on while one waits.
should_keep_note() {
    local note waiting_tool
    note=$(cat "$folder_of_notes/$name.json")
    if [[ $note != *'"state":"needs_approval"'* ]]; then
        [ "$event_name" = PostToolBatch ] # Only useful for ending a wait.
        return
    fi
    waiting_tool=$(field detail "$note")
    [ -n "$waiting_tool" ] || return 1 # Not known, so anything might be the answer.

    case "$event_name" in
        UserPromptSubmit) return 1 ;;
        # Reminders name no tool, so keep the note that does.
        Notification) return 0 ;;
    esac
    [ "$helper" = "$(field agent "$note")" ] || return 0
    case "$event_name" in
        PostToolUse | PostToolUseFailure) [ "$tool" != "$waiting_tool" ] ;;
        # Claude says when all its tools have ended, refused ones too. For others, a new tool is the only clue.
        PreToolUse) [ "$kind" = claude ] ;;
        *) return 1 ;;
    esac
}

save_note() {
    local folder pid temporary="$folder_of_notes/.$name.$$"
    pid=$(agent_pid)
    # The agent has quit. Process 1 is macOS itself, so its note would never be cleaned up.
    [ "$pid" -gt 1 ] || return
    folder=$(field cwd)
    [ -n "$folder" ] || folder=$(field workspace_roots.0) # Cursor

    mkdir -p "$folder_of_notes"
    # Written aside, then renamed, so the app never reads half a file.
    printf '{"state":"%s","folder":"%s","detail":"%s","agent":"%s","pid":%d,"updated":%d}\n' \
        "$state" "$(escaped "$folder")" "$tool" "$helper" "$pid" "$(date +%s)" > "$temporary" &&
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

    # Which helper agent this came from. Empty for the main one.
    if [ "$kind" = grok ]; then helper=$(field subagentType); else helper=$(field agent_id); fi
    helper=${helper//[^A-Za-z0-9 ._:-]/_}
    helper=${helper:0:80}
    event_name=$(field hook_event_name)

    tool=
    case "$state" in
        working | needs_approval)
            tool=$(field tool_name)
            tool=${tool//[^A-Za-z0-9 ._:-]/_}
            tool=${tool:0:80} ;;
        # A helper agent finishing doesn't mean the main one has.
        *) [ -n "$helper" ] && return ;;
    esac
    case "$event_name:$state" in
        PermissionRequest:* | *:failed | *:idle | *:remove) ;;
        *) should_keep_note && return ;;
    esac

    # Cursor has one stop event and says in it how the turn went.
    if [ "$kind" = cursor ] && [ "$state" = done ]; then
        case "$(field status)" in error) state=failed ;; aborted) state=idle ;; esac
    fi

    if [ "$state" = remove ]; then rm -f "$folder_of_notes/$name.json"; else save_note; fi
}

main "$@"
exit 0
