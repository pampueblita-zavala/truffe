#!/bin/bash
# Truffe : capte les événements Claude Code pour le panneau de validation.
# Usage (depuis ~/.claude/settings.json) : hook.sh <NomEvenement>, JSON sur l'entrée standard.
# Ne décide jamais rien seul : il n'autorise ou ne refuse que si TU as cliqué dans le panneau.

EV="$1"
DIR="$HOME/.claude/truffe"
mkdir -p "$DIR/pending" "$DIR/decisions" "$DIR/done"
log() { printf '%s\t%s\t%s\n' "$(date '+%F %T')" "$SID" "$*" >> "$DIR/journal.log"; }
IN=$(cat)
SID=$(printf '%s' "$IN" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
[ -z "$SID" ] && exit 0

case "$EV" in
  PermissionRequest)
    NOW=$(date +%s)
    WAIT=0
    # On n'attend le panneau que s'il tourne (battement de cœur de moins de 10 s).
    if [ -f "$DIR/alive" ] && [ $((NOW - $(stat -f %m "$DIR/alive"))) -lt 10 ]; then
      WAIT=${TRUFFE_WAIT:-60}
    fi
    rm -f "$DIR/decisions/$SID"
    printf '{"ts":%s,"waitUntil":%s,"pid":%s,"input":%s}\n' "$NOW" "$((NOW + WAIT))" "$$" "$IN" > "$DIR/pending/$SID.json"
    TOOL=$(printf '%s' "$IN" | sed -n 's/.*"tool_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
    log "demande $TOOL (attente ${WAIT}s)"
    END=$((NOW + WAIT))
    while [ "$(date +%s)" -lt "$END" ]; do
      if [ -f "$DIR/decisions/$SID" ]; then
        D=$(cat "$DIR/decisions/$SID")
        rm -f "$DIR/decisions/$SID" "$DIR/pending/$SID.json"
        log "réponse du panneau : $D ($TOOL)"
        if [ "$D" = "allow" ]; then
          echo '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}'
        else
          echo '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"Refusé depuis le panneau Truffe"}}}'
        fi
        exit 0
      fi
      sleep 0.3
    done
    # Pas de réponse dans le panneau : la demande reste affichée, tu réponds dans Claude.
    [ "$WAIT" -gt 0 ] && log "pas de réponse du panneau, la main passe à Claude ($TOOL)"
    ;;
  PostToolUse|PostToolUseFailure|PermissionDenied|Stop|UserPromptSubmit|SessionEnd)
    [ -f "$DIR/pending/$SID.json" ] && log "demande close par $EV"
    rm -f "$DIR/pending/$SID.json"
    case "$EV" in PostToolUse|PostToolUseFailure|PermissionDenied|Stop) touch "$DIR/done/$SID" ;; esac
    ;;
esac
exit 0
