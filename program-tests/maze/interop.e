namespace interop

-- p interprets main.exw on every run, so it compiles this file and every builtin it
-- uses each time. getenv(), sprintf(), match(), trim(), to_number(), get_text() and
-- repeat() each bring in library files that take p 80 to 200 ms to compile on a t3.medium, so
-- this file uses none of them, and does the same work with the small routines below.

-- Returns the value of an environment variable, or 0 if it isn't set.
-- It reads /proc/self/environ, which holds NAME=value entries ending in a zero byte.
function environment(string name)
    integer file = open("/proc/self/environ", "rb")
    if file = -1 then
        return 0
    end if
    string entries = ""
    while true do
        object chunk = gets(file)
        if atom(chunk) then
            exit
        end if
        entries &= chunk
    end while
    close(file)
    name &= '='
    integer start = 1
    while start <= length(entries) do
        integer finish = find('\0', entries, start)
        if finish = 0 then
            finish = length(entries) + 1
        end if
        if finish - start >= length(name) and entries[start..start + length(name) - 1] = name then
            return entries[start + length(name)..finish - 1]
        end if
        start = finish + 1
    end while
    return 0
end function

object calls_path = environment("INTEROP_CALLS"),
       replies_path = environment("INTEROP_REPLIES")
if not string(calls_path) or not string(replies_path) then
    puts(2, "INTEROP_CALLS and INTEROP_REPLIES must be set.\n")
    abort(1)
end if

-- Binary mode, because text mode writes a carriage return before each new line.
integer calls = open(calls_path, "wb"),
        replies = open(replies_path, "rb")

constant WORD = machine_word()

-- Walks up the call stack to the nearest routine in main.exw and returns the line it is on.
-- A frame holds the address it was called from and a link to its caller's frame, at the
-- offsets that throw() in builtins/VM/pDiagN.e reads. An exception thrown with an address
-- and a routine number comes back with the line and the file filled in.
function caller_line()
    atom frame
    #ilASM{
        [32]
            mov eax,ebp
            lea edi,[frame]
            call :%pStoreMint
        [64]
            mov rax,rbp
            lea rdi,[frame]
            call :%pStoreMint
        []
          }
    for depth = 1 to 1000 do
        atom address = peekNS(frame + 3 * WORD, WORD, false),
             caller = peekNS(frame + 5 * WORD, WORD, false)
        if caller = 0 then
            exit
        end if
        integer routine = peekNS(caller + 2 * WORD, WORD, false)
        try
            throw({0, address, -1, routine})
        catch e
            if e[E_FILE] = "main.exw" and e[E_LINE] > 0 then
                return e[E_LINE]
            end if
        end try
        frame = caller
    end for
    return 0
end function

-- abort() inside a try block is an exception that the program could catch.
-- Clearing this frame's handler first makes it end the program.
procedure stop(integer code)
    #ilASM{
        [32]
            mov [ebp+16],ebx
        [64]
            mov [rbp+32],rbx
        []
          }
    abort(code)
end procedure

-- Returns the position of text in s, or 0, like match().
function position(string text, string s)
    for i = 1 to length(s) - length(text) + 1 do
        if s[i..i + length(text) - 1] = text then
            return i
        end if
    end for
    return 0
end function

-- Removes spaces, tabs, carriage returns and new lines from both ends, like trim().
function strip(string s)
    integer first = 1, last = length(s)
    while first <= last and find(s[first], " \t\r\n") do
        first += 1
    end while
    while last >= first and find(s[last], " \t\r\n") do
        last -= 1
    end while
    return s[first..last]
end function

-- Returns n zeros, like repeat('0', n).
function zeros(integer n)
    string result = ""
    for i = 1 to n do
        result &= '0'
    end for
    return result
end function

-- 10 to the power n, for n >= 0. Each power up to 10^27 is exact.
function ten_to(integer n)
    atom result = 1
    for i = 1 to n do
        result *= 10
    end for
    return result
end function

-- Writes a whole number as decimal digits, like sprintf("%d", n).
function digits(atom n)
    if n < 0 then
        return "-" & digits(-n)
    end if
    string result = ""
    while true do
        atom rest = floor(n / 10)
        result = (n - rest * 10 + '0') & result
        n = rest
        if n = 0 then
            exit
        end if
    end while
    return result
end function

-- Writes a number with 15 significant digits, like sprintf("%.15g", value).
function fifteen_digits(atom value)
    if value < 0 then
        -- Phix finds that nan is below 0, and so is -nan.
        if -value < 0 then
            return "nan"
        end if
        return "-" & fifteen_digits(-value)
    end if
    if value = 0 then
        return "0"
    end if
    if value > 1e308 * 10 then
        return "inf"
    end if
    -- value lies between 10^exponent and 10^(exponent + 1).
    integer exponent = 0
    while value >= ten_to(exponent + 1) do
        exponent += 1
    end while
    while value * ten_to(-exponent) < 1 do
        exponent -= 1
    end while
    atom scaled
    if exponent <= 14 then
        scaled = floor(value * ten_to(14 - exponent) + 0.5)
    else
        scaled = floor(value / ten_to(exponent - 14) + 0.5)
    end if
    if scaled >= 1e15 then
        scaled = floor(scaled / 10 + 0.5)
        exponent += 1
    end if
    string mantissa = digits(scaled)
    while mantissa[$] = '0' do
        mantissa = mantissa[1..$ - 1]
    end while
    if exponent < -4 or exponent >= 15 then
        string result = mantissa[1..1]
        if length(mantissa) > 1 then
            result &= "." & mantissa[2..$]
        end if
        string sign = "+"
        if exponent < 0 then
            sign = "-"
            exponent = -exponent
        end if
        string power = digits(exponent)
        if length(power) < 2 then
            power = "0" & power
        end if
        return result & "e" & sign & power
    end if
    if exponent < 0 then
        return "0." & zeros(-exponent - 1) & mantissa
    end if
    if length(mantissa) <= exponent + 1 then
        return mantissa & zeros(exponent + 1 - length(mantissa))
    end if
    return mantissa[1..exponent + 1] & "." & mantissa[exponent + 2..$]
end function

-- Reads a number such as 12, -2.5 or 1e-7, like to_number(). It returns 0 for any other text.
function read_number(string text)
    integer i = 1, sign = 1, places = 0, power = 0, power_sign = 1, seen = 0
    atom whole = 0
    if i <= length(text) and find(text[i], "+-") then
        if text[i] = '-' then
            sign = -1
        end if
        i += 1
    end if
    while i <= length(text) and text[i] >= '0' and text[i] <= '9' do
        whole = whole * 10 + text[i] - '0'
        seen = 1
        i += 1
    end while
    if i <= length(text) and text[i] = '.' then
        i += 1
        while i <= length(text) and text[i] >= '0' and text[i] <= '9' do
            whole = whole * 10 + text[i] - '0'
            places += 1
            seen = 1
            i += 1
        end while
    end if
    if not seen then
        return 0
    end if
    if i <= length(text) and find(text[i], "eE") then
        i += 1
        if i <= length(text) and find(text[i], "+-") then
            if text[i] = '-' then
                power_sign = -1
            end if
            i += 1
        end if
        if i > length(text) then
            return 0
        end if
        while i <= length(text) and text[i] >= '0' and text[i] <= '9' do
            power = power * 10 + text[i] - '0'
            i += 1
        end while
    end if
    if i <= length(text) then
        return 0
    end if
    power = power * power_sign - places
    if power >= 0 then
        return sign * whole * ten_to(power)
    end if
    return sign * whole / ten_to(-power)
end function

-- Sends one call with the line of main.exw that made it, and returns the reply's value.
-- It stops the program if the engine replies with an error, or says the scenario is complete.
global function exec(string name, sequence arguments = {})
    string message = name & "\t" & digits(caller_line())
    for i = 1 to length(arguments) do
        message &= '\t' & arguments[i]
    end for
    puts(calls, message & '\n')
    flush(calls)

    object reply = gets(replies)
    if atom(reply) then
        reply = ""
    elsif length(reply) and reply[$] = '\n' then
        reply = reply[1..$ - 1]
    end if

    string status = reply, result = ""
    integer tab = find('\t', reply)
    if tab then
        status = reply[1..tab - 1]
        result = reply[tab + 1..$]
    end if
    if status = "done" then
        stop(0)
    end if
    if status != "ok" then
        stop(1)
    end if
    return result
end function

global function from_number(atom value)
    if integer(value) then
        return digits(value)
    end if
    return fifteen_digits(value)
end function

global function from_boolean(bool value)
    return iff(value ? "true" : "false")
end function

global function as_number(string reply)
    return read_number(reply)
end function

-- Writes a tab, a new line, a carriage return and a backslash as \t, \n, \r and \\,
-- so that a field of an event stays on one line.
function escape(string text)
    string result = ""
    for i = 1 to length(text) do
        integer c = text[i]
        if c = '\\' then
            result &= "\\\\"
        elsif c = '\t' then
            result &= "\\t"
        elsif c = '\n' then
            result &= "\\n"
        elsif c = '\r' then
            result &= "\\r"
        else
            result &= c
        end if
    end for
    return result
end function

-- Splits a place in ex.err, such as "/x/main.exw:4 in function pick()", into its
-- line, its file's name and its routine's name, which is empty at the top level.
function place(string text)
    string where = text, routine = ""
    integer at = position(" in ", text)
    if at then
        where = text[1..at - 1]
        routine = text[at + 4..$]
        integer space = find(' ', routine)
        if space then
            routine = routine[space + 1..$]
        end if
        if length(routine) >= 2 and routine[$ - 1..$] = "()" then
            routine = routine[1..$ - 2]
        end if
    end if
    integer colon = rfind(':', where)
    if colon = 0 then
        return {"", where, routine}
    end if
    string file = where[1..colon - 1]
    integer slash = rfind('/', file)
    return {where[colon + 1..$], file[slash + 1..$], routine}
end function

-- After a run-time error, Phix writes the error to ex.err and then calls this routine.
-- ex.err starts with the place where the error happened and the message, then the
-- routine's variables, then a "... called from" line for each caller, outermost last.
-- A type error shows the source line and a caret line before the message.
-- This sends the error and its frames to the calls pipe. The engine also looks for
-- the error's line in stderr, so this copies the line that names main.exw there.
function crashed(object /*unused*/)
    integer err = open("ex.err", "rb")
    if err = -1 then
        return 0
    end if
    sequence lines = {}
    while true do
        object text = gets(err)
        if atom(text) then
            exit
        end if
        -- ex.err ends each line with a carriage return and a new line.
        while length(text) and find(text[$], "\r\n") do
            text = text[1..$ - 1]
        end while
        lines = append(lines, text)
    end while
    close(err)
    if length(lines) < 2 then
        return 0
    end if
    sequence frames = {place(lines[1])}
    string message = lines[2]
    integer first = 3
    if length(lines) >= 3 and length(strip(lines[3])) and strip(lines[3])[1] = '^' then
        message = strip(strip(lines[3])[2..$])
        first = 4
    end if
    for i = 1 to length(lines) do
        if position("Global & Local Variables", lines[i]) then
            exit
        end if
        if position("main.exw:", lines[i]) then
            puts(2, lines[i] & "\n")
            exit
        end if
    end for
    for i = first to length(lines) do
        if position("Global & Local Variables", lines[i]) then
            exit
        end if
        if position("... called from ", lines[i]) = 1 then
            frames = append(frames, place(lines[i][17..$]))
        end if
    end for
    string line = ""
    for i = 1 to length(frames) do
        if frames[i][2] = "main.exw" then
            line = frames[i][1]
            exit
        end if
    end for
    -- Phix has closed every file before it calls this routine, so it opens the pipe again.
    integer events = open(calls_path, "ab")
    if events = -1 then
        return 0
    end if
    puts(events, "@error_raised\truntime\t" & line & "\t\t" & escape(message) & "\n")
    for i = 1 to length(frames) do
        puts(events, "@error_frame_added\t" & frames[i][1] & "\t" & escape(frames[i][2]) & "\t" & escape(frames[i][3]) & "\n")
    end for
    close(events)
    return 0
end function
crash_routine(routine_id("crashed"))

{} = exec("program_started")
