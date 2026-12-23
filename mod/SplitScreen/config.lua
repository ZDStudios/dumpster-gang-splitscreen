-- Dumpster Gang split-screen settings. Save this file, then press F9 in game to reload it.

return {
    -- Who plays, and what they play with. One entry per player, 1 to 4 players.
    --   "keyboard"            normal keyboard and mouse. Only player 1 can use this.
    --   "pad1" .. "pad4"      first, second, third, fourth connected controller
    --   "keys1" .. "keys3"    a set of keys on the keyboard, acting as a controller (see below)
    -- Examples:
    --   { "keyboard", "pad1" }                    one on keyboard and mouse, one on a controller
    --   { "pad1", "pad2", "pad3", "pad4" }        everyone on controllers
    --   { "keyboard", "keys1", "pad1", "pad2" }   two sharing the keyboard, two on controllers
    --   { "keys1", "keys2" }                      everyone on one keyboard. Player 1's normal keys also keep
    --                                             working, unless another player's set uses them
    players = { "keyboard", "pad1" },

    -- Names of players 2 to 4. Player 1 keeps their Steam name.
    names = { [2] = "Player 2", [3] = "Player 3", [4] = "Player 4" },

    -- The extra players join when you pick Play > Play With Friends > Local Multiplayer in the main menu.
    -- true: they also join every other game you host, including Play Solo.
    -- F7 adds the next player and F8 removes the last one in any game you host.
    alwaysJoin = false,

    -- The exterminator goes for the closest raccoon he can see, and changes target when someone else gets closer.
    -- false: the original behaviour, where he usually sticks with the one he saw first.
    exterminatorPicksClosest = true,

    -- Screen layout. two: "side" or "stacked".  three: "top", "bottom", "columns" or "rows".
    layout = { two = "side", three = "top" },

    -- Size of each player's menus and HUD, for 2, 3 and 4 players. 1.0 is normal size.
    hudScale = { [2] = 0.7, [3] = 0.55, [4] = 0.55 },

    -- Keyboard key sets. Left side is the controller button, right side the key.
    -- Keys used by an active set stop working for player 1.
    lookSpeed = 0.7,
    keySets = {
        keys1 = {
            MoveUp = "I", MoveDown = "K", MoveLeft = "J", MoveRight = "L",
            LookUp = "UP", LookDown = "DOWN", LookLeft = "LEFT", LookRight = "RIGHT",
            A = "N",             -- jump, climb, select
            B = "M",             -- let go of wall, back
            X = "U",             -- interact
            Y = "H",             -- bark
            LT = "RSHIFT",       -- sprint
            RT = "O",            -- pick up, stand
            LB = "COMMA",        -- emote wheel, task list
            RB = "PERIOD",       -- drop hat
            Start = "BACKSPACE", -- pause
            Back = "MINUS",      -- show or hide controls
            DUp = "7", DDown = "8", DLeft = "OPENBRACKET", DRight = "CLOSEBRACKET",
        },
        keys2 = {
            MoveUp = "W", MoveDown = "S", MoveLeft = "A", MoveRight = "D",
            LookUp = "T", LookDown = "G", LookLeft = "F", LookRight = "Y",
            A = "SPACE", B = "C", X = "E", Y = "R", LT = "LSHIFT", RT = "Q",
            LB = "V", RB = "X", Start = "TAB", Back = "Z",
            DUp = "1", DDown = "2", DLeft = "3", DRight = "4",
        },
        keys3 = {   -- needs a number pad
            MoveUp = "NUM8", MoveDown = "NUM5", MoveLeft = "NUM4", MoveRight = "NUM6",
            LookUp = "HOME", LookDown = "END", LookLeft = "DELETE", LookRight = "PAGEDOWN",
            A = "NUM0", B = "NUMDOT", X = "NUM7", Y = "NUM9", LT = "NUMPLUS", RT = "NUM1",
            LB = "NUM2", RB = "NUM3", Start = "NUMMULTIPLY", Back = "NUMDIVIDE",
            DUp = "INSERT", DDown = "PAGEUP",
        },
    },
}
