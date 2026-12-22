#!/bin/bash
# Pocket's hook. Coding agents run this when something happens, and it notes the
# new state in ~/.pocket/sessions/<agent>-<session id>.json for the app to show.
#
# Usage: pocket-hook.sh <agent> <state>      (the event's JSON arrives on stdin)
# States: working, needs_approval, done, failed, idle, or remove to delete the note.
#
# The note holds only the state, folder, tool name, helper agent id, process id and time.
# When Claude asks for something, the whole question also goes in ~/.pocket/requests until it is
# answered, so the notch can show it. Prompts and replies are never saved.
#
# Agents read a hook's output and exit code as instructions. So it always exits 0, and prints
# nothing except an answer you gave in the notch.

exec 3>&1 >/dev/null 2>&1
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

# True while Pocket is open. It keeps its process id in this file.
pocket_is_open() {
    local pid
    read -r pid < "$HOME/.pocket/answering" && [ "$pid" -gt 1 ] && kill -0 "$pid"
}

# True when a person started this Claude in a terminal. Scripts that run Claude have no question on
# screen, so waiting would only hold them up.
has_person_at_terminal() {
    local session
    session=$(cat "$HOME/.claude/sessions/$(agent_pid).json")
    [ "$(field entrypoint "$session")" = cli ]
}

# True until the session moves on, such as when you answer in the terminal instead.
is_still_waiting() {
    local note
    read -r note < "$folder_of_notes/$name.json" && [[ $note == *'"state":"needs_approval"'* ]]
}

# Shows Claude's question in the notch and passes on your answer. Claude asks in the terminal at
# the same time, and whichever is answered first counts. Without an answer this prints nothing.
ask_in_notch() {
    local folder="$HOME/.pocket/requests"
    request="$folder/$name.$$" # Not local, so the clean-up below still knows it.
    trap 'rm -f "$request.json" "$request.answer" "$request.new"' EXIT
    mkdir -p "$folder"
    printf '%s' "$event" > "$request.new" && mv -f "$request.new" "$request.json" || return
    save_note

    # Stop just before Claude's own limit of an hour.
    while [ "$SECONDS" -lt 3590 ] && is_still_waiting && pocket_is_open; do
        if [ -f "$request.answer" ]; then
            # Another helper agent may still be waiting for its own answer.
            local open_requests=("$folder/$name".*.json)
            state=working
            [ "${#open_requests[@]}" -gt 1 ] || save_note
            cat "$request.answer" >&3
            return
        fi
        sleep 0.3
    done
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

    if [ "$state" = remove ]; then
        rm -f "$folder_of_notes/$name.json"
    elif [ "$kind:$event_name" = claude:PermissionRequest ] && pocket_is_open && has_person_at_terminal; then
        ask_in_notch
    else
        save_note
    fi
}

main "$@"
exit 0
