#!/usr/bin/env bash

# Synopsis:
# Test bin/build-program.sh and bin/run-program.sh by building the programs in
# program-tests, and running one with a stand-in for the caller on the other
# end of the two named pipes.

# Output:
# One line per test, and the differences for each test that fails.

# Example:
# ./bin/run-program-tests.sh

set -uo pipefail

# bin/run-program.sh sends this line before the program starts.
launched=$'@launched\tprograms.stdout\tprograms.executed_lines\tprograms.stdout_per_line\tprograms.structured_errors\n'
exit_code=0

build_dir="$(mktemp -d)"
for program in maze variables prints runtime-error; do
  cp -r "program-tests/${program}" "${build_dir}/${program}"
  if output="$(bin/build-program.sh "${build_dir}/${program}" 2>&1)" && [[ -z "${output}" ]]; then
    echo "${program} builds and the build prints nothing: passed"
  else
    echo "${program} builds and the build prints nothing: failed"
    echo "output: ${output}"
    exit_code=1
  fi
done
program=maze

# Runs the built program, answers each call with the next argument (or "ok"
# once they run out), and compares the calls, the output and the exit code.
function check {
  local name="${1}" expected_calls="${2}" expected_output="${3}" expected_exit_code="${4}"
  shift 4
  local work_dir line calls="" output actual_exit_code
  work_dir="$(mktemp -d)"
  mkfifo "${work_dir}/calls" "${work_dir}/replies"

  INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
    bin/run-program.sh "${build_dir}/${program}" > "${work_dir}/output" 2>&1 &
  local pid=$!

  exec 3< "${work_dir}/calls" 4> "${work_dir}/replies"
  while IFS= read -r line <&3; do
    calls+="${line}"$'\n'
    [[ "${line}" == @* ]] && continue
    printf '%b\n' "${1:-ok}" >&4
    shift || true
  done
  exec 3<&- 4>&-

  wait "${pid}"
  actual_exit_code=$?
  output="$(cat "${work_dir}/output")"

  # An expected output of "*" matches any output, such as Phix's own error report,
  # and an expected exit code of "*" matches any code but 0.
  if [[ "${calls}" == "${expected_calls}" && ( "${expected_output}" == "*" || "${output}" == "${expected_output}" ) && ( "${actual_exit_code}" == "${expected_exit_code}" || ( "${expected_exit_code}" == "*" && "${actual_exit_code}" != 0 ) ) ]]; then
    echo "${name}: passed"
  else
    echo "${name}: failed"
    echo "calls: expected $(printf '%q' "${expected_calls}"), got $(printf '%q' "${calls}")"
    echo "output: expected $(printf '%q' "${expected_output}"), got $(printf '%q' "${output}")"
    echo "exit code: expected ${expected_exit_code}, got ${actual_exit_code}"
    exit_code=1
  fi
}

check "calls carry their lines and replies reach the program" \
  "${launched}"$'program_started\t1\n@line_started\t3\nmove\t3\n@line_started\t4\ncan_move\t4\n@line_started\t5\nturn_left\t5\n@line_started\t15\n@line_started\t11\n@stdout_written\t11\tfinished\\n\n@line_started\t12\n' "finished" 3 \
  'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" \
  "${launched}"$'program_started\t1\n@line_started\t3\nmove\t3\n@line_started\t4\ncan_move\t4\n@line_started\t7\nturn_right\t7\n@line_started\t15\n@line_started\t11\n@stdout_written\t11\tfinished\\n\n@line_started\t12\n' "finished" 3 \
  'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" \
  "${launched}"$'program_started\t1\n@line_started\t3\nmove\t3\n' "" 1 \
  'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" \
  "${launched}"$'program_started\t1\n@line_started\t3\nmove\t3\n' "" 0 \
  'ok' 'done'

program=variables
check "lines and the variables they change are traced" \
  "${launched}"$'program_started\t1\n@line_started\t13\n@line_started\t3\n@variable_changed\t3\tn\t2\n@line_started\t4\n@variable_changed\t4\tdone\t0\n@line_started\t5\n@variable_changed\t5\ti\t1\n@line_started\t6\nmove\t6\n@line_started\t7\n@variable_changed\t7\tdone\t1\n@line_started\t5\n@variable_changed\t5\ti\t2\n@line_started\t6\nmove\t6\n@line_started\t7\n@variable_changed\t7\tdone\t2\n@line_started\t5\n@variable_changed\t5\ti\t3\n@line_started\t9\n@variable_changed\t13\tsteps\t2\n@line_started\t14\n@variable_changed\t14\tnames\t{"a","b"}\n' "" 0

program=prints
check "prints are sent with the line that prints them" \
  "${launched}"$'program_started\t1\n@line_started\t7\n@line_started\t3\n@variable_changed\t3\tname\t"bob"\n@line_started\t4\n@stdout_written\t7\thi bob\\n\n@line_started\t8\n@stdout_written\t8\t7\n@stdout_written\t8\t\\n\n' $'hi bob\n7' 0

program=runtime-error
check "a runtime error is sent with its frames" \
  "${launched}"$'program_started\t1\n@line_started\t7\nmove\t7\n@line_started\t8\n@line_started\t3\n@variable_changed\t3\ts\t{1,2}\n@variable_changed\t3\ti\t5\n@line_started\t4\n@error_raised\truntime\t4\t\tindex 5 out of bounds, reading sequence length 2\n@error_frame_added\t4\tmain.exw\tpick\n@error_frame_added\t8\tmain.exw\t\n' "*" "*" \
  'ok'

work_dir="$(mktemp -d)"
cp -r program-tests/syntax-error "${work_dir}/program"
expected_output=$'main.exw:5\nend if\n^ illegal use of reserved word'
output="$(bin/build-program.sh "${work_dir}/program" 2>&1)"
actual_exit_code=$?
# Keep the three lines of the error, without the folder in front of the file's name.
output="$(grep -v -e '^$' -e '^Press Enter' <<< "${output}")"
output="${output/#${work_dir}\/program\//}"
if [[ "${output}" == "${expected_output}" && "${actual_exit_code}" == 1 && ! -e "${work_dir}/program/main" ]]; then
  echo "a syntax error names its line and builds nothing: passed"
else
  echo "a syntax error names its line and builds nothing: failed"
  echo "output: expected $(printf '%q' "${expected_output}"), got $(printf '%q' "${output}")"
  echo "exit code: expected 1, got ${actual_exit_code}"
  exit_code=1
fi

calls_file="${work_dir}/calls"
INTEROP_CALLS="${calls_file}" bin/build-program.sh "${work_dir}/program" > /dev/null 2>&1
expected_calls="${launched}"$'@error_raised\tsyntax\t5\t\tillegal use of reserved word\tfile\tmain.exw\tstart_column\t1\traw\tmain.exw:5\\nend if\\n^ illegal use of reserved word\n'
calls="$(cat "${calls_file}")"$'\n'
if [[ "${calls}" == "${expected_calls}" ]]; then
  echo "a syntax error is sent with its line and column: passed"
else
  echo "a syntax error is sent with its line and column: failed"
  echo "calls: expected $(printf '%q' "${expected_calls}"), got $(printf '%q' "${calls}")"
  exit_code=1
fi

exit ${exit_code}
