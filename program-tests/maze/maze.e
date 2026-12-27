include interop.e

-- Moves the character one cell forward.
global procedure move()
    {} = interop:exec("move")
end procedure

-- Turns the character 90 degrees to its left.
global procedure turn_left()
    {} = interop:exec("turn_left")
end procedure

-- Turns the character 90 degrees to its right.
global procedure turn_right()
    {} = interop:exec("turn_right")
end procedure

-- Says whether the cell ahead of the character is free.
global function can_move()
    return interop:exec("can_move") = "true"
end function

-- Says whether the cell to the character's left is free.
global function can_turn_left()
    return interop:exec("can_turn_left") = "true"
end function

-- Says whether the cell to the character's right is free.
global function can_turn_right()
    return interop:exec("can_turn_right") = "true"
end function
