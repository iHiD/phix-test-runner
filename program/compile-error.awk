# Turns p's compile error into an @error_raised event.
# p prints the place as "<path>:<line>", then the source line, then a caret line
# "<spaces>^ <message>". The caret sits under the column, counted from 1. If the line
# is too wide for the console, p cuts its start, puts ".." in front, and moves the
# caret to match, so the column is found again from the student's own line.
# Usage: awk -f compile-error.awk <build output>
function escape(text) {
  gsub(/\\/, "\\\\", text)
  gsub(/\t/, "\\t", text)
  gsub(/\r/, "\\r", text)
  gsub(/\n/, "\\n", text)
  return text
}
function kind(message) {
  if (message ~ /expected|illegal use of reserved word|unexpected|missing|unrecognised|unknown escape|invalid/) return "syntax"
  return "compile"
}
place == "" && match($0, /:[0-9]+$/) {
  place = substr($0, 1, RSTART - 1)
  line = substr($0, RSTART + 1)
  source_at = NR + 1
  next
}
NR == source_at { source = $0; next }
NR == source_at + 1 && match($0, /^ *\^/) {
  column = RLENGTH
  message = substr($0, RLENGTH + 1)
  sub(/^ +/, "", message)
  file = place
  sub(/.*\//, "", file)
  if (substr(source, 1, 2) == "..") {
    shown = substr(source, 3)
    while ((getline text < file) > 0) {
      if (++read == line) break
    }
    at = index(text, shown)
    if (at > 0) column = at + column - 3
  }
  raw = escape(file ":" line "\n" source "\n" $0)
  printf "@error_raised\t%s\t%s\t\t%s\tfile\t%s\tstart_column\t%d\traw\t%s\n", kind(message), line, escape(message), escape(file), column, raw
  exit
}
