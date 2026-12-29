#!/usr/bin/env sh

# Synopsis:
# Build the program in a folder, once, before bin/run-program.sh runs it.

# Arguments:
# $1: path to the folder that holds the program, with main.exw as its entry file

# Output:
# Writes the executable to main in the same folder.
# Prints the compiler's errors and warnings, and exits with the compiler's exit code.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\tprograms.stdout\tprograms.executed_lines\tprograms.stdout_per_line\n' > "${INTEROP_CALLS}"
fi

cd "$1" || exit 1

# -c compiles main.exw to an executable, and -norun stops p running it afterwards.
# -nopause stops p waiting for the Enter key after an error or a warning.
# p prints its errors and warnings to stdout, and they belong in the error output.
exec p -c -norun -nopause main.exw 1>&2
