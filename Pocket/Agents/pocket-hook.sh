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
folder_of_requests="$HOME/.pocket/requests"

# Prints one text value from the event, or from other JSON if given, or nothing.
# plutil ships with macOS and reads JSON.
field() {
    local value
    value=$(printf '%s' "${2:-$readable_event}" | plutil -extract "$1" raw -expect string -o - -) && printf '%s' "$value"
}

# Like field, but cut down to a short, plain name that is safe in a note.
name_field() {
    local value
    value=$(field "$@")
    value=${value//[^A-Za-z0-9 ._:-]/_}
    printf '%s' "${value:0:80}"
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

write_note() {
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

# Writes the note, then checks it is still right. Hooks run at the same time, so a question may have
# come or gone meanwhile. Whoever writes last also checks last, so no lock is needed.
save_note() {
    local wanted=$state
    write_note
    while true; do
        if has_open_request; then
            [ "$state" = needs_approval ] && return
            state=needs_approval
            tool=$(name_field tool_name "$(cat "$open_request")")
            helper=$(name_field agent_id "$(cat "$open_request")")
        else
            [ "$state" = "$wanted" ] && return
            state=$wanted
        fi
        write_note
    done
}

# True if this session has a question in the notch without an answer yet. Sets open_request to its file.
# Requests are named <session>.<helper agent>.<checksum of what it asks>.<waiting script's process id>.
has_open_request() {
    local pid
    for open_request in "$folder_of_requests/$name".*.json; do
        pid=${open_request%.json}
        [ ! -f "${open_request%.json}.answer" ] && kill -0 "${pid##*.}" && return
    done
    return 1
}

# Prints the start of the name for a request from this event's agent. Main agents have an empty part.
agent_requests() { printf '%s' "$folder_of_requests/$name.${helper//[^A-Za-z0-9_-]/_}"; }

# Prints a checksum of what the tool was given, which tells apart several uses of one tool.
input_checksum() {
    local input=
    # Once answered, a question's input holds the answers too. So only compare what was asked.
    [ "$tool" = AskUserQuestion ] && input=$(printf '%s' "$readable_event" | plutil -extract tool_input.questions json -r -o - -)
    [ -n "$input" ] || input=$(printf '%s' "$readable_event" | plutil -extract tool_input json -r -o - -)
    input=$(printf '%s' "$tool $input" | cksum)
    printf '%s' "${input%% *}"
}

# Ends the waits this event shows are over, by deleting their requests. True if there were any.
# Claude gives requests no id. So if several ask exactly the same and one is answered in the terminal, it
# can't be known which. Then all of them leave the notch, is_unclear is set, and a file ending in .left
# counts how many are still waiting in the terminal.
end_requests() {
    local file ended=1 matching waiting=0 left
    is_unclear=
    set -- "$folder_of_requests/$name".*
    [ -e "$1" ] || return
    case "$event_name:$state" in
        UserPromptSubmit:* | *:failed | *:idle | *:remove) matching="$folder_of_requests/$name" ;;
        # A helper agent in the background can still be waiting when the main one stops.
        PostToolBatch:* | Stop:*) matching=$(agent_requests) ;;
        PostToolUse:* | PostToolUseFailure:*)
            matching="$(agent_requests).$(input_checksum)"
            # The one answered in the notch has ended, and its request has already gone. Leave the others.
            for file in "$matching".*.passed; do
                [ -f "$file" ] && rm -f "$file" && return
            done
            if read -r left < "$matching.left"; then
                if [ "$left" -gt 1 ]; then echo $((left - 1)) > "$matching.left"; else rm -f "$matching.left"; fi
                return 0
            fi
            for file in "$matching".*.json; do
                file=${file%.json}
                kill -0 "${file##*.}" && waiting=$((waiting + 1))
            done
            [ "$waiting" -gt 1 ] && is_unclear=1 ;;
        *) return 1 ;;
    esac
    rm -f "$matching".*.passed "$matching".*.left
    [ -n "$is_unclear" ] && echo $((waiting - 1)) > "$matching.left"
    for file in "$matching".*.json; do
        [ -f "$file" ] && rm -f "$file" && ended=0
    done
    return "$ended"
}

# True if identical requests are still waiting in the terminal.
has_some_left() {
    set -- "$folder_of_requests/$name".*.left
    [ -f "$1" ]
}

# True while a Pocket is open. Each keeps its process id in a file of its own.
pocket_is_open() {
    local pid marker
    for marker in "$HOME/.pocket/answering"*; do
        read -r pid < "$marker" && [ "$pid" -gt 1 ] && kill -0 "$pid" && return
    done
    return 1
}

# True when a person is using this Claude, in a terminal or in an app's chat window. Scripts that run
# Claude have no question on screen, so waiting would only hold them up.
has_person_watching() {
    local session
    session=$(cat "$HOME/.claude/sessions/$(agent_pid).json")
    case "$(field entrypoint "$session")" in cli | orca | claude-desktop | claude-vscode) ;; *) return 1 ;; esac
}

# Shows Claude's question in the notch and passes on your answer. Claude asks in its own window at
# the same time, and whichever is answered first counts. Without an answer this prints nothing.
ask_in_notch() {
    local agent
    agent=$(agent_pid)
    request="$(agent_requests).$(input_checksum).$$" # Not local, so the clean-up below still knows it.
    trap 'rm -f "$request.json" "$request.answer" "$request.new"' EXIT
    mkdir -p "$folder_of_requests"
    # An answer already here was left by an older script that had the same process id.
    rm -f "$request.answer"
    printf '%s' "$event" > "$request.new" && mv -f "$request.new" "$request.json"
    save_note

    # The request is deleted when the session moves on, such as when you answer in the terminal.
    # Stop just before Claude's own limit of an hour.
    while [ "$SECONDS" -lt 3590 ] && [ -f "$request.json" ] && pocket_is_open && kill -0 "$agent"; do
        if [ -f "$request.answer" ]; then
            # The note already says so if another question is still open, here or in the terminal.
            state=working
            has_open_request || has_some_left || save_note
            # Says this one was answered here, for when Claude reports that its tool has run.
            : > "$request.passed"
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
    # plutil can't read text with a zero character in it, so leave those out when looking things up.
    readable_event=$event
    [[ $event == *'\u0000'* ]] && readable_event=$(printf '%s' "$event" | sed -E 's/(\\\\)|\\u0000/\1/g')

    # Grok also runs the hooks in Claude's and Cursor's settings. Those are still Grok.
    [ -n "$GROK_HOOK_EVENT" ] && kind=grok

    local id
    id=$(field session_id)
    [ -n "$id" ] || id=$(field conversation_id) # Cursor
    [ -n "$id" ] || return
    id=${id//[^A-Za-z0-9_-]/_}
    name="$kind-${id:0:100}"

    # Which helper agent this came from. Empty for the main one.
    if [ "$kind" = grok ]; then helper=$(name_field subagentType); else helper=$(name_field agent_id); fi
    event_name=$(field hook_event_name)

    tool=
    case "$state" in
        working | needs_approval) tool=$(name_field tool_name) ;;
        # A helper agent finishing doesn't mean the main one has.
        *) [ -n "$helper" ] && return ;;
    esac
    if [ "$event_name" != PermissionRequest ]; then
        end_requests
        local has_ended=$?
        if [ -n "$is_unclear" ]; then
            state=needs_approval
            save_note
            return
        fi
        # Other questions may still be open, and then the note already says so.
        has_open_request && return
        has_some_left && return
        case "$has_ended:$state" in
            0:* | *:failed | *:idle | *:remove) ;;
            *) should_keep_note && return ;;
        esac
    fi

    # Cursor has one stop event and says in it how the turn went.
    if [ "$kind" = cursor ] && [ "$state" = done ]; then
        case "$(field status)" in error) state=failed ;; aborted) state=idle ;; esac
    fi

    if [ "$state" = remove ]; then
        rm -f "$folder_of_notes/$name.json"
    elif [ "$kind:$event_name" = claude:PermissionRequest ] && pocket_is_open && has_person_watching; then
        ask_in_notch
    else
        save_note
    fi
}

main "$@"
exit 0
