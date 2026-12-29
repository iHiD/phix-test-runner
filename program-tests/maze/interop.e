namespace interop

object calls_path = getenv("INTEROP_CALLS"),
       replies_path = getenv("INTEROP_REPLIES")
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

-- Sends one call with the line of main.exw that made it, and returns the reply's value.
-- It stops the program if the engine replies with an error, or says the scenario is complete.
global function exec(string name, sequence arguments = {})
    string message = name & sprintf("\t%d", caller_line())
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
        return sprintf("%d", value)
    end if
    return sprintf("%.15g", value)
end function

global function from_boolean(bool value)
    return iff(value ? "true" : "false")
end function

global function as_number(string reply)
    return to_number(reply)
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
    integer at = match(" in ", text)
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
    object lines = get_text("ex.err", GT_LF_STRIPPED)
    if atom(lines) or length(lines) < 2 then
        return 0
    end if
    sequence frames = {place(lines[1])}
    string message = lines[2]
    integer first = 3
    if length(lines) >= 3 and length(trim(lines[3])) and trim(lines[3])[1] = '^' then
        message = trim(trim(lines[3])[2..$])
        first = 4
    end if
    for i = 1 to length(lines) do
        if match("Global & Local Variables", lines[i]) then
            exit
        end if
        if match("main.exw:", lines[i]) then
            puts(2, lines[i] & "\n")
            exit
        end if
    end for
    for i = first to length(lines) do
        if match("Global & Local Variables", lines[i]) then
            exit
        end if
        if match("... called from ", lines[i]) = 1 then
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
