#!/bin/zsh
# Run the four command suites, then reopen only the files produced by this run.
set -u
ROOT="${0:A:h:h}"
T=$(mktemp -d) || exit 1
trap 'rm -rf -- "$T"' EXIT
export PYTHONDONTWRITEBYTECODE=1
if ! python3 "$ROOT/Scripts/make-templates.py" "$T/templates"; then
  echo "FAILED generating outline template" >&2
  exit 1
fi
typeset -a names pids
names=(document spreadsheet presentation outline)
for n in "${names[@]}"; do
  case "$n" in
    document) input="$ROOT/Tests/fixtures/sample.docx" ;;
    spreadsheet) input="$ROOT/Tests/fixtures/sample.xlsx" ;;
    presentation) input="$ROOT/Tests/fixtures/sample.pptx" ;;
    outline) input="$T/templates/blank.pptx" ;;
  esac
  mkdir -p "$T/$n" || exit 1
  cat "$ROOT/Tests/commands/common.js" "$ROOT/Tests/commands/$n.js" > "$T/$n.js" || exit 1
  QO_OUT="$T/$n" QO_EVAL="$T/$n.js" "$ROOT/Scripts/probe.sh" "$input" > "$T/$n.log" 2>&1 &
  pids+=($!)
done
rc=0
for i in {1..4}; do
  n=${names[$i]}
  if ! wait ${pids[$i]}; then echo "FAILED $n probe exited unsuccessfully"; rc=1; fi
  cat "$T/$n.log"
  if ! grep -Eq '^[[:space:]]*eval: [1-9][0-9]* commands, 0 problems[[:space:]]*$' "$T/$n.log"; then
    echo "FAILED $n command assertions or missing summary"; rc=1
  fi
done
for entry in document:docx spreadsheet:xlsx presentation:pptx outline:pptx; do
  n=${entry%:*}; e=${entry#*:}; base=sample; [[ "$n" == outline ]] && base=blank
  saved="$T/$n/saved-$base.$e"
  if [[ ! -s "$saved" ]]; then echo "FAILED $n saved file missing"; rc=1; continue; fi
  mkdir -p "$T/reopen-$n" || exit 1
  if env -u QO_EVAL QO_OUT="$T/reopen-$n" "$ROOT/Scripts/probe.sh" "$saved" > "$T/reopen-$n.log" 2>&1 && grep -q 'laid out' "$T/reopen-$n.log" && ! grep -Eqi 'exception|FAILED' "$T/reopen-$n.log"; then
    echo "  reopened $n saved $e"
  else
    echo "FAILED $n saved $e does not reopen"
    cat "$T/reopen-$n.log"; rc=1
  fi
done
exit $rc
