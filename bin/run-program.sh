#!/usr/bin/env sh

# Synopsis:
# Run the program in a folder once. bin/build-program.sh must have built it.

# Arguments:
# $1: path to the folder that holds the program

# Environment:
# INTEROP_CALLS and INTEROP_REPLIES are the paths of two named pipes, set by the caller.
# The program inherits them, and its library uses them to talk to the caller.
# WORLDS_LINE_LIMIT is the number of lines to report before the tracer stops (10000 if unset).

# Output:
# The program's output, error output and exit code.

# Example:
# INTEROP_CALLS=/tmp/calls INTEROP_REPLIES=/tmp/replies ./bin/run-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/run-program.sh path/to/program/folder/" >&2
    exit 1
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    printf '@launched\tprograms.stdout\tprograms.executed_lines\tprograms.stdout_per_line\tprograms.structured_errors\n' >&9
fi

cd "$1" || exit 1

# p interprets main.exw, because only an interpreted program reaches pTrace.e, which
# the Dockerfile patches to send each line of main.exw that runs, and each variable it
# changes, to the calls pipe, and each print to stdout with its line. WORLDS_TRACE turns that on.
# -batch stops p printing the error report and waiting for the Enter key after an error,
# because interop.e reports the error from ex.err.
export WORLDS_TRACE=1
exec p -batch main.exw
