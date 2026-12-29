; Sokoban's levels (sokoban.s): the first Microban set by David W. Skinner
; (April 2000), as far as they fit the screen, 20 by 11 tiles: 139 of its
; 155. "These sets may be freely distributed provided they remain properly
; credited": the game's list of levels names them, and so must any other
; use of this file.
;
; Drawn as Sokoban programs write them (XSB): # a wall, $ a crate, . a
; goal, * a crate on a goal, @ the player, + the player on a goal, - the
; floor. A space is outside the walls. Every level is closed: the floor
; never reaches the edge of the drawing, so the game need not look for it.
;
; In memory a level is a row of bits, the first in bit 7: 4 for its width
; less 5 and 4 for its height and 1, then the tiles within the edges row by
; row. The edges are wall, or outside, which is kept as wall too: the game
; shows a wall only where it touches a tile that is not (so a loose piece
; of wall drawn here is not shown, and an open corner is closed). A tile is
; as many ones as its number, then a 0, but no 0 after the last number, 6:
;
;   0 floor or wall, whichever is guessed, 1 the other of the two,
;   2 a crate, 3 a goal, 4 the player, 5 a crate on a goal,
;   6 the player on a goal
;
; The guess goes by the tiles to the left, above, and between those: wall
; when two of these three are so: the left one is wall, the one above is,
; the one between them is not. That follows a wall's edge round its corners.
;
; Every IN_GROUP levels begin at a byte, and level_groups tells where: a
; level is found by reading those before it in its group.

IN_GROUP        = 8
IN_OTHER        = 1
IN_CRATE        = 2
IN_GOAL         = 3
IN_PLAYER       = 4
IN_HOME         = 5
IN_LAST         = 6

level_count     .set 0
.macro PUT_BIT bit
        level_bits .set (level_bits << 1) | (bit)
        level_used .set level_used + 1
        .if level_used = 8
        .byte   level_bits
        level_bytes .set level_bytes + 1
        level_bits .set 0
        level_used .set 0
        .endif
.endmacro
.macro PUT_BITS value, count
        .repeat count, n
        PUT_BIT ((value) >> (count - 1 - n)) & 1
        .endrepeat
.endmacro
.macro PUT_TILE number
        .repeat number
        PUT_BIT 1
        .endrepeat
        .if number < IN_LAST
        PUT_BIT 0
        .endif
.endmacro
; The last byte of a group.
.macro GROUP_END
        .if level_count > 0
        .if level_used > 0
        .byte   (level_bits << (8 - level_used)) & $FF
        .endif
        .assert level_bytes < 255, error, "a group is read with one index byte"
        .endif
.endmacro
.macro LEVEL ww, hh
        .if level_count .mod IN_GROUP = 0
        GROUP_END
        .ident(.sprintf("group_%d", level_count / IN_GROUP)):
        level_bytes .set 0
        level_bits .set 0
        level_used .set 0
        .endif
        level_count .set level_count + 1
        level_w .set ww
        level_h .set hh
        level_y .set 0
        level_above .set $FFFFF         ; the row before's walls, a bit each
        .assert ww >= 5 && ww <= 20 && hh >= 3 && hh <= 11, error, "a level's size"
        PUT_BITS ww - 5, 4
        PUT_BITS hh + 1, 4
.endmacro
; Floor (0) or wall (1), at a place in the row.
.macro PUT_GUESSED wall, place
        level_guess .set ((level_row >> (place - 1)) & 1) + ((level_above >> place) & 1) + 1 - ((level_above >> (place - 1)) & 1)
        .if (level_guess >= 2) = (wall)
        PUT_TILE 0
        .else
        PUT_TILE IN_OTHER
        .endif
        level_row .set level_row | ((wall) << place)
.endmacro
.macro ROW tiles
        .assert .strlen(tiles) = level_w, error, "a row is as wide as its level"
        level_row .set 0
        .repeat .strlen(tiles), n
        level_tile .set .strat(tiles, n)
        .if level_y = 0 || level_y = level_h - 1 || n = 0 || n = level_w - 1
        .if level_tile <> '#' && level_tile <> ' '
        .error  "a level is closed"
        .endif
        level_row .set level_row | (1 << n)
        .elseif level_tile = '#' || level_tile = ' '
        PUT_GUESSED 1, n
        .elseif level_tile = '-'
        PUT_GUESSED 0, n
        .elseif level_tile = '$'
        PUT_TILE IN_CRATE
        .elseif level_tile = '.'
        PUT_TILE IN_GOAL
        .elseif level_tile = '@'
        PUT_TILE IN_PLAYER
        .elseif level_tile = '*'
        PUT_TILE IN_HOME
        .elseif level_tile = '+'
        PUT_TILE IN_LAST
        .else
        .error  "no such tile"
        .endif
        .endrepeat
        level_above .set level_row
        level_y .set level_y + 1
.endmacro
.macro LEVEL_END
        .assert level_y = level_h, error, "a level has as many rows as it says"
.endmacro
.macro LEVELS_END
        GROUP_END
        .assert level_count = LEVELS, error, "LEVELS is how many there are"
level_groups:
        .repeat (LEVELS + IN_GROUP - 1) / IN_GROUP, n
        .word   .ident(.sprintf("group_%d", n))
        .endrepeat
.endmacro

LEVELS          = 139

        LEVEL   6, 7                    ; 1: Microban 1
        ROW     "####  "
        ROW     "#-.#  "
        ROW     "#--###"
        ROW     "#*@--#"
        ROW     "#--$-#"
        ROW     "#--###"
        ROW     "####  "
        LEVEL_END
        LEVEL   6, 7                    ; 2: Microban 2
        ROW     "######"
        ROW     "#----#"
        ROW     "#-#@-#"
        ROW     "#-$*-#"
        ROW     "#-.*-#"
        ROW     "#----#"
        ROW     "######"
        LEVEL_END
        LEVEL   9, 6                    ; 3: Microban 3
        ROW     "  ####   "
        ROW     "###--####"
        ROW     "#-----$-#"
        ROW     "#-#--#$-#"
        ROW     "#-.-.#@-#"
        ROW     "#########"
        LEVEL_END
        LEVEL   8, 6                    ; 4: Microban 4
        ROW     "########"
        ROW     "#------#"
        ROW     "#-.**$@#"
        ROW     "#------#"
        ROW     "#####--#"
        ROW     "    ####"
        LEVEL_END
        LEVEL   8, 7                    ; 5: Microban 5
        ROW     " #######"
        ROW     " #-----#"
        ROW     " #-.$.-#"
        ROW     "##-$@$-#"
        ROW     "#--.$.-#"
        ROW     "#------#"
        ROW     "########"
        LEVEL_END
        LEVEL   12, 6                    ; 6: Microban 6
        ROW     "###### #####"
        ROW     "#----###---#"
        ROW     "#-$$-----#@#"
        ROW     "#-$-#...---#"
        ROW     "#---########"
        ROW     "#####       "
        LEVEL_END
        LEVEL   7, 8                    ; 7: Microban 7
        ROW     "#######"
        ROW     "#-----#"
        ROW     "#-.$.-#"
        ROW     "#-$.$-#"
        ROW     "#-.$.-#"
        ROW     "#-$.$-#"
        ROW     "#--@--#"
        ROW     "#######"
        LEVEL_END
        LEVEL   6, 7                    ; 8: Microban 9
        ROW     "##### "
        ROW     "#.--##"
        ROW     "#@$$-#"
        ROW     "##---#"
        ROW     " ##--#"
        ROW     "  ##.#"
        ROW     "   ###"
        LEVEL_END
        LEVEL   11, 8                    ; 9: Microban 10
        ROW     "      #####"
        ROW     "      #.--#"
        ROW     "      #.#-#"
        ROW     "#######.#-#"
        ROW     "#-@-$-$-$-#"
        ROW     "#-#-#-#-###"
        ROW     "#-------#  "
        ROW     "#########  "
        LEVEL_END
        LEVEL   9, 8                    ; 10: Microban 11
        ROW     "  ###### "
        ROW     "  #----# "
        ROW     "  #-##@##"
        ROW     "###-#-$-#"
        ROW     "#-..#-$-#"
        ROW     "#-------#"
        ROW     "#--######"
        ROW     "####     "
        LEVEL_END
        LEVEL   9, 8                    ; 11: Microban 12
        ROW     "#####    "
        ROW     "#---##   "
        ROW     "#-$--#   "
        ROW     "##-$-####"
        ROW     " ###@.--#"
        ROW     "  #--.#-#"
        ROW     "  #-----#"
        ROW     "  #######"
        LEVEL_END
        LEVEL   7, 9                    ; 12: Microban 13
        ROW     "####   "
        ROW     "#.-##  "
        ROW     "#.@-#  "
        ROW     "#.-$#  "
        ROW     "##$-###"
        ROW     " #-$--#"
        ROW     " #----#"
        ROW     " #--###"
        ROW     " ####  "
        LEVEL_END
        LEVEL   7, 6                    ; 13: Microban 14
        ROW     "#######"
        ROW     "#-----#"
        ROW     "#-#-#-#"
        ROW     "#.-$*@#"
        ROW     "#---###"
        ROW     "#####  "
        LEVEL_END
        LEVEL   9, 7                    ; 14: Microban 15
        ROW     "     ### "
        ROW     "######@##"
        ROW     "#----.*-#"
        ROW     "#---#---#"
        ROW     "#####$#-#"
        ROW     "    #---#"
        ROW     "    #####"
        LEVEL_END
        LEVEL   10, 8                    ; 15: Microban 16
        ROW     " ####     "
        ROW     " #--####  "
        ROW     " #-----## "
        ROW     "##-##---# "
        ROW     "#.-.#-@$##"
        ROW     "#---#-$$-#"
        ROW     "#--.#----#"
        ROW     "##########"
        LEVEL_END
        LEVEL   6, 7                    ; 16: Microban 17
        ROW     "##### "
        ROW     "#-@-# "
        ROW     "#...# "
        ROW     "#$$$##"
        ROW     "#----#"
        ROW     "#----#"
        ROW     "######"
        LEVEL_END
        LEVEL   7, 9                    ; 17: Microban 18
        ROW     "#######"
        ROW     "#-----#"
        ROW     "#.-.--#"
        ROW     "#-##-##"
        ROW     "#--$-# "
        ROW     "###$-# "
        ROW     "  #@-# "
        ROW     "  #--# "
        ROW     "  #### "
        LEVEL_END
        LEVEL   8, 8                    ; 18: Microban 19
        ROW     "########"
        ROW     "#---..-#"
        ROW     "#--@$$-#"
        ROW     "#####-##"
        ROW     "   #--# "
        ROW     "   #--# "
        ROW     "   #--# "
        ROW     "   #### "
        LEVEL_END
        LEVEL   9, 8                    ; 19: Microban 20
        ROW     "#######  "
        ROW     "#-----###"
        ROW     "#--@$$..#"
        ROW     "####-##-#"
        ROW     "  #-----#"
        ROW     "  #--####"
        ROW     "  #--#   "
        ROW     "  ####   "
        LEVEL_END
        LEVEL   7, 6                    ; 20: Microban 21
        ROW     "####   "
        ROW     "#--####"
        ROW     "#-.-.-#"
        ROW     "#-$$#@#"
        ROW     "##----#"
        ROW     " ######"
        LEVEL_END
        LEVEL   7, 9                    ; 21: Microban 22
        ROW     "#####  "
        ROW     "#---###"
        ROW     "#.-.--#"
        ROW     "#---#-#"
        ROW     "##-#--#"
        ROW     " #@$$-#"
        ROW     " #----#"
        ROW     " #--###"
        ROW     " ####  "
        LEVEL_END
        LEVEL   7, 7                    ; 22: Microban 23
        ROW     "#######"
        ROW     "#--*--#"
        ROW     "#-----#"
        ROW     "##-#-##"
        ROW     " #$@.# "
        ROW     " #---# "
        ROW     " ##### "
        LEVEL_END
        LEVEL   7, 7                    ; 23: Microban 24
        ROW     "# #####"
        ROW     "  #---#"
        ROW     "###$$@#"
        ROW     "#---###"
        ROW     "#-----#"
        ROW     "#-.-.-#"
        ROW     "#######"
        LEVEL_END
        LEVEL   7, 7                    ; 24: Microban 25
        ROW     " ####  "
        ROW     " #--###"
        ROW     " #-$$-#"
        ROW     "##...-#"
        ROW     "#--@$-#"
        ROW     "#---###"
        ROW     "#####  "
        LEVEL_END
        LEVEL   6, 8                    ; 25: Microban 26
        ROW     " #####"
        ROW     " #-@-#"
        ROW     " #---#"
        ROW     "###$-#"
        ROW     "#-...#"
        ROW     "#-$$-#"
        ROW     "###--#"
        ROW     "  ####"
        LEVEL_END
        LEVEL   7, 7                    ; 26: Microban 27
        ROW     "###### "
        ROW     "#---.# "
        ROW     "#-##-##"
        ROW     "#--$$@#"
        ROW     "#-#---#"
        ROW     "#.--###"
        ROW     "#####  "
        LEVEL_END
        LEVEL   7, 7                    ; 27: Microban 28
        ROW     "#####  "
        ROW     "#---#  "
        ROW     "#-@-#  "
        ROW     "#-$$###"
        ROW     "##.-.-#"
        ROW     " #----#"
        ROW     " ######"
        LEVEL_END
        LEVEL   11, 9                    ; 28: Microban 29
        ROW     "     ##### "
        ROW     "     #---##"
        ROW     "     #----#"
        ROW     " ######---#"
        ROW     "##-----#.-#"
        ROW     "#-$-$-@--##"
        ROW     "#-######.# "
        ROW     "#--------# "
        ROW     "########## "
        LEVEL_END
        LEVEL   6, 7                    ; 29: Microban 30
        ROW     "####  "
        ROW     "#--###"
        ROW     "#-$$-#"
        ROW     "#...-#"
        ROW     "#-@$-#"
        ROW     "#---##"
        ROW     "##### "
        LEVEL_END
        LEVEL   7, 7                    ; 30: Microban 31
        ROW     "  #### "
        ROW     " ##--# "
        ROW     "##@$.##"
        ROW     "#-$$--#"
        ROW     "#-.-.-#"
        ROW     "###---#"
        ROW     "  #####"
        LEVEL_END
        LEVEL   7, 7                    ; 31: Microban 32
        ROW     " ####  "
        ROW     "##--###"
        ROW     "#-----#"
        ROW     "#.**$@#"
        ROW     "#---###"
        ROW     "##--#  "
        ROW     " ####  "
        LEVEL_END
        LEVEL   7, 7                    ; 32: Microban 33
        ROW     "#######"
        ROW     "#.-#--#"
        ROW     "#--$--#"
        ROW     "#.-$#@#"
        ROW     "#--$--#"
        ROW     "#.-#--#"
        ROW     "#######"
        LEVEL_END
        LEVEL   9, 6                    ; 33: Microban 34
        ROW     "  ####   "
        ROW     "###--####"
        ROW     "#-------#"
        ROW     "#@$***.-#"
        ROW     "#-------#"
        ROW     "#########"
        LEVEL_END
        LEVEL   6, 10                    ; 34: Microban 35
        ROW     " #### "
        ROW     "##--# "
        ROW     "#.-$# "
        ROW     "#.$-# "
        ROW     "#.$-# "
        ROW     "#.$-# "
        ROW     "#.-$##"
        ROW     "#---@#"
        ROW     "##---#"
        ROW     " #####"
        LEVEL_END
        LEVEL   15, 5                    ; 35: Microban 36
        ROW     "####           "
        ROW     "#--############"
        ROW     "#-$-$-$-$-$-@-#"
        ROW     "#-.....-------#"
        ROW     "###############"
        LEVEL_END
        LEVEL   9, 8                    ; 36: Microban 37
        ROW     "      ###"
        ROW     "##### #.#"
        ROW     "#---###.#"
        ROW     "#---$-#.#"
        ROW     "#-$--$--#"
        ROW     "#####@#-#"
        ROW     "    #---#"
        ROW     "    #####"
        LEVEL_END
        LEVEL   10, 7                    ; 37: Microban 38
        ROW     "##########"
        ROW     "#--------#"
        ROW     "#-##.###-#"
        ROW     "#-#-$$-.-#"
        ROW     "#-.-@$##-#"
        ROW     "#####----#"
        ROW     "    ######"
        LEVEL_END
        LEVEL   10, 9                    ; 38: Microban 39
        ROW     "#####     "
        ROW     "#---####  "
        ROW     "#-#-#-.#  "
        ROW     "#----$-###"
        ROW     "###-#$.--#"
        ROW     "#---#@---#"
        ROW     "#-#-######"
        ROW     "#---#     "
        ROW     "#####     "
        LEVEL_END
        LEVEL   7, 6                    ; 39: Microban 40
        ROW     " ##### "
        ROW     " #---# "
        ROW     "##---##"
        ROW     "#-$$$-#"
        ROW     "#-.+.-#"
        ROW     "#######"
        LEVEL_END
        LEVEL   8, 6                    ; 40: Microban 41
        ROW     "####### "
        ROW     "#-----# "
        ROW     "#@$$$-##"
        ROW     "#--#...#"
        ROW     "##----##"
        ROW     " ###### "
        LEVEL_END
        LEVEL   7, 8                    ; 41: Microban 42
        ROW     "   ####"
        ROW     "   #--#"
        ROW     "   #@-#"
        ROW     "####$.#"
        ROW     "#---$.#"
        ROW     "#-#-$.#"
        ROW     "#----##"
        ROW     "###### "
        LEVEL_END
        LEVEL   9, 9                    ; 42: Microban 43
        ROW     "     ####"
        ROW     "     #-@#"
        ROW     "     #--#"
        ROW     "######-.#"
        ROW     "#---$--.#"
        ROW     "#--$$#-.#"
        ROW     "#----####"
        ROW     "###--#   "
        ROW     "  ####   "
        LEVEL_END
        LEVEL   5, 3                    ; 43: Microban 44
        ROW     "#####"
        ROW     "#@$.#"
        ROW     "#####"
        LEVEL_END
        LEVEL   6, 7                    ; 44: Microban 45
        ROW     "######"
        ROW     "#...-#"
        ROW     "#--$-#"
        ROW     "#-#$##"
        ROW     "#--$-#"
        ROW     "#--@-#"
        ROW     "######"
        LEVEL_END
        LEVEL   7, 8                    ; 45: Microban 46
        ROW     " ######"
        ROW     "##----#"
        ROW     "#--##-#"
        ROW     "#-#-$-#"
        ROW     "#--*-.#"
        ROW     "##-#@##"
        ROW     " #---# "
        ROW     " ##### "
        LEVEL_END
        LEVEL   11, 7                    ; 46: Microban 47
        ROW     "  #######  "
        ROW     "###-----#  "
        ROW     "#-$-$---#  "
        ROW     "#-###-#####"
        ROW     "#-@-.-.---#"
        ROW     "#---###---#"
        ROW     "##### #####"
        LEVEL_END
        LEVEL   8, 8                    ; 47: Microban 48
        ROW     "######  "
        ROW     "#--@-#  "
        ROW     "#--#-## "
        ROW     "#-.#--##"
        ROW     "#-.$$$-#"
        ROW     "#-.#---#"
        ROW     "####---#"
        ROW     "   #####"
        LEVEL_END
        LEVEL   8, 10                    ; 48: Microban 49
        ROW     "######  "
        ROW     "#-@--#  "
        ROW     "#-$#-#  "
        ROW     "#-$--#  "
        ROW     "#-$-##  "
        ROW     "###-####"
        ROW     " #--#--#"
        ROW     " #...--#"
        ROW     " #-----#"
        ROW     " #######"
        LEVEL_END
        LEVEL   10, 7                    ; 49: Microban 50
        ROW     "  ####    "
        ROW     "###--#####"
        ROW     "#--$--@..#"
        ROW     "#-$----#-#"
        ROW     "###-####-#"
        ROW     "  #------#"
        ROW     "  ########"
        LEVEL_END
        LEVEL   8, 7                    ; 50: Microban 51
        ROW     "####    "
        ROW     "#--###  "
        ROW     "#----###"
        ROW     "#--$*@-#"
        ROW     "###-.#-#"
        ROW     "  #----#"
        ROW     "  ######"
        LEVEL_END
        LEVEL   6, 8                    ; 51: Microban 52
        ROW     "  ####"
        ROW     "###-@#"
        ROW     "#--$-#"
        ROW     "#--*.#"
        ROW     "#--*.#"
        ROW     "#--$-#"
        ROW     "###--#"
        ROW     "  ####"
        LEVEL_END
        LEVEL   7, 7                    ; 52: Microban 53
        ROW     " ##### "
        ROW     "##.-.##"
        ROW     "#-*-*-#"
        ROW     "#--#--#"
        ROW     "#-$-$-#"
        ROW     "##-@-##"
        ROW     " ##### "
        LEVEL_END
        LEVEL   12, 8                    ; 53: Microban 54
        ROW     "      ######"
        ROW     "      #----#"
        ROW     "  #####-.--#"
        ROW     "###--###.--#"
        ROW     "#-$--$--.-##"
        ROW     "#-@$$-#-.-# "
        ROW     "##----##### "
        ROW     " ######     "
        LEVEL_END
        LEVEL   10, 8                    ; 54: Microban 55
        ROW     "########  "
        ROW     "#-@-#--#  "
        ROW     "#------#  "
        ROW     "#####$-#  "
        ROW     "    #--###"
        ROW     " ## #$-..#"
        ROW     " ## #--###"
        ROW     "    ####  "
        LEVEL_END
        LEVEL   7, 6                    ; 55: Microban 56
        ROW     "#####  "
        ROW     "#---###"
        ROW     "#--$--#"
        ROW     "##*-.-#"
        ROW     " #---@#"
        ROW     " ######"
        LEVEL_END
        LEVEL   8, 9                    ; 56: Microban 57
        ROW     "  ####  "
        ROW     "  #--#  "
        ROW     "  #@-#  "
        ROW     "  #--#  "
        ROW     "###-####"
        ROW     "#----*-#"
        ROW     "#--$---#"
        ROW     "#####.-#"
        ROW     "    ####"
        LEVEL_END
        LEVEL   7, 7                    ; 57: Microban 58
        ROW     "####   "
        ROW     "#--####"
        ROW     "#.*$--#"
        ROW     "#-.$#-#"
        ROW     "##-@--#"
        ROW     " #---##"
        ROW     " ##### "
        LEVEL_END
        LEVEL   13, 9                    ; 58: Microban 59
        ROW     "############ "
        ROW     "#----------# "
        ROW     "#-#######-@##"
        ROW     "#-#---------#"
        ROW     "#-#--$---#--#"
        ROW     "#-$$-#####--#"
        ROW     "###--# #-...#"
        ROW     "  #### #----#"
        ROW     "       ######"
        LEVEL_END
        LEVEL   10, 10                    ; 59: Microban 60
        ROW     " #########"
        ROW     " #-------#"
        ROW     "##@#####-#"
        ROW     "#--#---#-#"
        ROW     "#--#---$.#"
        ROW     "#--##$##.#"
        ROW     "##$##--#.#"
        ROW     "#---$--#.#"
        ROW     "#---#--###"
        ROW     "########  "
        LEVEL_END
        LEVEL   9, 10                    ; 60: Microban 61
        ROW     "######## "
        ROW     "#------# "
        ROW     "#-####-# "
        ROW     "#-#...@# "
        ROW     "#-###$###"
        ROW     "#-#-----#"
        ROW     "#--$$-$-#"
        ROW     "####---##"
        ROW     "   #.### "
        ROW     "   ###   "
        LEVEL_END
        LEVEL   13, 6                    ; 61: Microban 62
        ROW     "   ##########"
        ROW     "####----##--#"
        ROW     "#--$$$....$@#"
        ROW     "#------###--#"
        ROW     "#---#### ####"
        ROW     "#####        "
        LEVEL_END
        LEVEL   19, 6                    ; 62: Microban 63
        ROW     "#####   ####       "
        ROW     "#---#####-.#       "
        ROW     "#-------$--########"
        ROW     "###--####-.$----@-#"
        ROW     "  #--#  #--####---#"
        ROW     "  ####  ####  #####"
        LEVEL_END
        LEVEL   10, 9                    ; 63: Microban 64
        ROW     " ######   "
        ROW     "##----#   "
        ROW     "#---$-#   "
        ROW     "#--$$-#   "
        ROW     "###-.#####"
        ROW     "  ##.#-@-#"
        ROW     "   #.--$-#"
        ROW     "   #.-####"
        ROW     "   ####   "
        LEVEL_END
        LEVEL   9, 9                    ; 64: Microban 65
        ROW     "  ###### "
        ROW     "  #----# "
        ROW     "  #--$-# "
        ROW     " ####$-# "
        ROW     "##-$-$-# "
        ROW     "#....#-##"
        ROW     "#-----@-#"
        ROW     "##--#---#"
        ROW     " ########"
        LEVEL_END
        LEVEL   7, 8                    ; 65: Microban 67
        ROW     "#####  "
        ROW     "#---## "
        ROW     "#-#--# "
        ROW     "#@$*.##"
        ROW     "##--.-#"
        ROW     " #-$#-#"
        ROW     " ##---#"
        ROW     "  #####"
        LEVEL_END
        LEVEL   10, 7                    ; 66: Microban 68
        ROW     " ####     "
        ROW     " #--######"
        ROW     "##----$--#"
        ROW     "#-.#-$---#"
        ROW     "#-.#$#####"
        ROW     "#-.@-#    "
        ROW     "######    "
        LEVEL_END
        LEVEL   11, 8                    ; 67: Microban 69
        ROW     "####  #### "
        ROW     "#--####--# "
        ROW     "#--#--#--# "
        ROW     "#--#----$##"
        ROW     "#--.-.#$--#"
        ROW     "#@-##-#-$-#"
        ROW     "#---.-#---#"
        ROW     "###########"
        LEVEL_END
        LEVEL   8, 10                    ; 68: Microban 70
        ROW     "#####   "
        ROW     "#-@-####"
        ROW     "#------#"
        ROW     "#-$-$$-#"
        ROW     "##$##--#"
        ROW     "#---####"
        ROW     "#-..--# "
        ROW     "##..--# "
        ROW     " ###--# "
        ROW     "   #### "
        LEVEL_END
        LEVEL   13, 9                    ; 69: Microban 71
        ROW     "###########  "
        ROW     "#-----#---###"
        ROW     "#-$@$-#-.--.#"
        ROW     "#-##-###-##-#"
        ROW     "#-#-------#-#"
        ROW     "#-#---#---#-#"
        ROW     "#-#########-#"
        ROW     "#-----------#"
        ROW     "#############"
        LEVEL_END
        LEVEL   10, 11                    ; 70: Microban 72
        ROW     "  ####    "
        ROW     " ##--#####"
        ROW     " #--$--@-#"
        ROW     " #--$#---#"
        ROW     "####-#####"
        ROW     "#--#---#  "
        ROW     "#----$-#  "
        ROW     "#-..#--#  "
        ROW     "#--.####  "
        ROW     "#--##     "
        ROW     "####      "
        LEVEL_END
        LEVEL   8, 10                    ; 71: Microban 73
        ROW     "####    "
        ROW     "#--#####"
        ROW     "#-$$-$-#"
        ROW     "#------#"
        ROW     "##-##-##"
        ROW     "#...#@# "
        ROW     "#-###-##"
        ROW     "#------#"
        ROW     "#--#---#"
        ROW     "########"
        LEVEL_END
        LEVEL   11, 8                    ; 72: Microban 74
        ROW     " ####      "
        ROW     " #--#######"
        ROW     " #$-@#---.#"
        ROW     "##-#$$---.#"
        ROW     "#--$--##..#"
        ROW     "#---#-#####"
        ROW     "###---#    "
        ROW     "  #####    "
        LEVEL_END
        LEVEL   10, 7                    ; 73: Microban 75
        ROW     " #######  "
        ROW     "##-....## "
        ROW     "#---######"
        ROW     "#---$-$-@#"
        ROW     "###--$-$-#"
        ROW     "  ###----#"
        ROW     "    ######"
        LEVEL_END
        LEVEL   10, 11                    ; 74: Microban 76
        ROW     " #####    "
        ROW     "##---#    "
        ROW     "#----#####"
        ROW     "#--#.#---#"
        ROW     "#@-#.#-$-#"
        ROW     "#--#.#--##"
        ROW     "#----#--# "
        ROW     "##--##$$# "
        ROW     " ##-----# "
        ROW     "  #--#### "
        ROW     "  ####    "
        LEVEL_END
        LEVEL   11, 7                    ; 75: Microban 77
        ROW     "########## "
        ROW     "#-@-....-# "
        ROW     "#---####$##"
        ROW     "##-#--$-$-#"
        ROW     " #-$------#"
        ROW     " #---######"
        ROW     " #####     "
        LEVEL_END
        LEVEL   11, 8                    ; 76: Microban 78
        ROW     " #######   "
        ROW     "##-----##  "
        ROW     "#--$-$--#  "
        ROW     "#-$-$-$-#  "
        ROW     "##-###-####"
        ROW     " #@--.....#"
        ROW     " ##-----###"
        ROW     "  #######  "
        LEVEL_END
        LEVEL   10, 6                    ; 77: Microban 79
        ROW     " #########"
        ROW     " #----#--#"
        ROW     "##-$#$#--#"
        ROW     "#--.$.@--#"
        ROW     "#--.#----#"
        ROW     "##########"
        LEVEL_END
        LEVEL   10, 11                    ; 78: Microban 80
        ROW     "####      "
        ROW     "#--#######"
        ROW     "#--.-##-.#"
        ROW     "#-$#----.#"
        ROW     "##-##-#-.#"
        ROW     " #----#--#"
        ROW     " ####-#--#"
        ROW     "  #-@$-###"
        ROW     "  #-$$-#  "
        ROW     "  #----#  "
        ROW     "  ######  "
        LEVEL_END
        LEVEL   6, 9                    ; 79: Microban 81
        ROW     " #####"
        ROW     " #---#"
        ROW     " #-.-#"
        ROW     "##-*-#"
        ROW     "#--*##"
        ROW     "#--@##"
        ROW     "##-$-#"
        ROW     " #---#"
        ROW     " #####"
        LEVEL_END
        LEVEL   8, 8                    ; 80: Microban 82
        ROW     "#####   "
        ROW     "#---### "
        ROW     "#-.---##"
        ROW     "##*#$--#"
        ROW     "#-.#-$-#"
        ROW     "#-@##-##"
        ROW     "#-----# "
        ROW     "####### "
        LEVEL_END
        LEVEL   8, 10                    ; 81: Microban 83
        ROW     "######  "
        ROW     "#----## "
        ROW     "#-$-$-##"
        ROW     "##-$$--#"
        ROW     " #-#---#"
        ROW     " #-##-##"
        ROW     " #--.-.#"
        ROW     " #-@.-.#"
        ROW     " #--####"
        ROW     " ####   "
        LEVEL_END
        LEVEL   12, 10                    ; 82: Microban 84
        ROW     "########    "
        ROW     "#--...-#    "
        ROW     "#--###-##   "
        ROW     "#--#-$--#   "
        ROW     "##-#@$--#   "
        ROW     " #-#-$--#   "
        ROW     " #-###-#####"
        ROW     " #---------#"
        ROW     " #---###---#"
        ROW     " ##### #####"
        LEVEL_END
        LEVEL   11, 11                    ; 83: Microban 85
        ROW     "       ####"
        ROW     " #######--#"
        ROW     " #-$------#"
        ROW     " #---$-$--#"
        ROW     " #-########"
        ROW     "##-#-.--#  "
        ROW     "#--#-#--#  "
        ROW     "#--@-.-##  "
        ROW     "##-#-#-#   "
        ROW     " #---.-#   "
        ROW     " #######   "
        LEVEL_END
        LEVEL   9, 8                    ; 84: Microban 86
        ROW     "    #### "
        ROW     "  ###--##"
        ROW     " ##-$---#"
        ROW     "##-$--#-#"
        ROW     "#-@#$$--#"
        ROW     "#-..--###"
        ROW     "#-..###  "
        ROW     "#####    "
        LEVEL_END
        LEVEL   9, 10                    ; 85: Microban 87
        ROW     "     ####"
        ROW     "######--#"
        ROW     "#-------#"
        ROW     "#--...-.#"
        ROW     "##$######"
        ROW     "#-$--#   "
        ROW     "#---$### "
        ROW     "##--$--# "
        ROW     " ##-@--# "
        ROW     "  ###### "
        LEVEL_END
        LEVEL   10, 9                    ; 86: Microban 89
        ROW     "##########"
        ROW     "#---##---#"
        ROW     "#-$--$@#-#"
        ROW     "####-#-$-#"
        ROW     "   #.#--##"
        ROW     " # #.#-$# "
        ROW     " # #.---# "
        ROW     " # #.---# "
        ROW     "   ###### "
        LEVEL_END
        LEVEL   10, 7                    ; 87: Microban 90
        ROW     " ######## "
        ROW     " #--@---# "
        ROW     " #-$--$-# "
        ROW     "###-##-###"
        ROW     "#--$..$--#"
        ROW     "#---..---#"
        ROW     "##########"
        LEVEL_END
        LEVEL   11, 5                    ; 88: Microban 91
        ROW     "###########"
        ROW     "#----.##--#"
        ROW     "#-$$@..$$-#"
        ROW     "#---##.---#"
        ROW     "###########"
        LEVEL_END
        LEVEL   15, 10                    ; 89: Microban 92
        ROW     "  ####         "
        ROW     "  #--#    #####"
        ROW     "  #--#    #---#"
        ROW     "  #--######.#-#"
        ROW     "####--$----.--#"
        ROW     "#---$$#-###.#-#"
        ROW     "#---#---# #---#"
        ROW     "######### #@-##"
        ROW     "          #--# "
        ROW     "          #### "
        LEVEL_END
        LEVEL   11, 11                    ; 90: Microban 93
        ROW     " ######### "
        ROW     "##---#---##"
        ROW     "#----#----#"
        ROW     "#--$-#-$--#"
        ROW     "#---*.*---#"
        ROW     "####.@.####"
        ROW     "#---*.*---#"
        ROW     "#--$-#-$--#"
        ROW     "#----#----#"
        ROW     "##---#---##"
        ROW     " ######### "
        LEVEL_END
        LEVEL   9, 8                    ; 91: Microban 94
        ROW     "#########"
        ROW     "#-@-#---#"
        ROW     "#-$-$---#"
        ROW     "##$###-##"
        ROW     "#--...--#"
        ROW     "#---#---#"
        ROW     "######--#"
        ROW     "     ####"
        LEVEL_END
        LEVEL   8, 8                    ; 92: Microban 95
        ROW     "########"
        ROW     "#@-----#"
        ROW     "#-.$$.-#"
        ROW     "#-$..$-#"
        ROW     "#-$..$-#"
        ROW     "#-.$$.-#"
        ROW     "#------#"
        ROW     "########"
        LEVEL_END
        LEVEL   11, 11                    ; 93: Microban 96
        ROW     "  ######   "
        ROW     "  #----#   "
        ROW     "  #----#   "
        ROW     "#####--#   "
        ROW     "#---#.#####"
        ROW     "#---$@$---#"
        ROW     "#####.#---#"
        ROW     "   ##-##-##"
        ROW     "   #---$.# "
        ROW     "   #---### "
        ROW     "   #####   "
        LEVEL_END
        LEVEL   14, 10                    ; 94: Microban 97
        ROW     "   ####       "
        ROW     "   #--########"
        ROW     "####-$-$.....#"
        ROW     "#---$---######"
        ROW     "#@###-###     "
        ROW     "#--$--#       "
        ROW     "#-$-#-#       "
        ROW     "##-#--#       "
        ROW     " #----#       "
        ROW     " ######       "
        LEVEL_END
        LEVEL   16, 10                    ; 95: Microban 98
        ROW     "#####           "
        ROW     "#---## ####     "
        ROW     "#--$-###-.#     "
        ROW     "#-$---$--.#     "
        ROW     "##-$#####.# ####"
        ROW     "#-$--# #-.###--#"
        ROW     "#----# #-.#--@-#"
        ROW     "###--# #-------#"
        ROW     "  #### ##-----##"
        ROW     "        ####### "
        LEVEL_END
        LEVEL   8, 8                    ; 96: Microban 100
        ROW     "####### "
        ROW     "#-@#--# "
        ROW     "#.$---# "
        ROW     "#.-#-$##"
        ROW     "#.$#---#"
        ROW     "#.-#-$-#"
        ROW     "#--#---#"
        ROW     "########"
        LEVEL_END
        LEVEL   11, 8                    ; 97: Microban 102
        ROW     "###########"
        ROW     "#....#----#"
        ROW     "#--#---$$-#"
        ROW     "#--@--##--#"
        ROW     "#-----##$-#"
        ROW     "######--$-#"
        ROW     "     #----#"
        ROW     "     ######"
        LEVEL_END
        LEVEL   8, 8                    ; 98: Microban 103
        ROW     "  ##### "
        ROW     "  #-.-##"
        ROW     "###-$--#"
        ROW     "#-.-$#@#"
        ROW     "#-#$-.-#"
        ROW     "#--$-###"
        ROW     "##-.-#  "
        ROW     " #####  "
        LEVEL_END
        LEVEL   9, 9                    ; 99: Microban 104
        ROW     "    #####"
        ROW     "#####---#"
        ROW     "#----$--#"
        ROW     "#--$#$#@#"
        ROW     "###-#---#"
        ROW     "  #-...-#"
        ROW     "  ###--##"
        ROW     "    #--# "
        ROW     "    #### "
        LEVEL_END
        LEVEL   11, 11                    ; 100: Microban 105
        ROW     " #### #### "
        ROW     "##--###--##"
        ROW     "#---#-#---#"
        ROW     "#--*.-.*--#"
        ROW     "###$---$###"
        ROW     " #---@---# "
        ROW     "###$---$###"
        ROW     "#--*.-.*--#"
        ROW     "#---#-#---#"
        ROW     "##--###--##"
        ROW     " #### #### "
        LEVEL_END
        LEVEL   10, 9                    ; 101: Microban 106
        ROW     " ######## "
        ROW     " #------# "
        ROW     " #@---$-# "
        ROW     "##-###$-# "
        ROW     "#-.....###"
        ROW     "#-$-$-$--#"
        ROW     "######-#-#"
        ROW     "     #---#"
        ROW     "     #####"
        LEVEL_END
        LEVEL   8, 8                    ; 102: Microban 107
        ROW     "########"
        ROW     "#------#"
        ROW     "#-$***-#"
        ROW     "#-*--*-#"
        ROW     "#-*--*-#"
        ROW     "#-***.-#"
        ROW     "#-----@#"
        ROW     "########"
        LEVEL_END
        LEVEL   15, 8                    ; 103: Microban 108
        ROW     "####     ##### "
        ROW     "#--###   #---##"
        ROW     "#----#   #$-$-#"
        ROW     "#..#-#####-#--#"
        ROW     "#--@----#-$-$-#"
        ROW     "#..#---------##"
        ROW     "##---######### "
        ROW     " #####         "
        LEVEL_END
        LEVEL   9, 9                    ; 104: Microban 110
        ROW     "  ####   "
        ROW     "  #--#   "
        ROW     "  #-$####"
        ROW     "###.-.--#"
        ROW     "#-$-#-$-#"
        ROW     "#--.-.###"
        ROW     "####$-#  "
        ROW     "   #-@#  "
        ROW     "   ####  "
        LEVEL_END
        LEVEL   11, 9                    ; 105: Microban 114
        ROW     "######     "
        ROW     "#----###   "
        ROW     "#--#-$-#   "
        ROW     "#--$-@-#   "
        ROW     "##-##-#####"
        ROW     "#--#......#"
        ROW     "#-$-$-$-$-#"
        ROW     "##---######"
        ROW     " #####     "
        LEVEL_END
        LEVEL   12, 8                    ; 106: Microban 115
        ROW     "    #####   "
        ROW     "#####---####"
        ROW     "#-----#----#"
        ROW     "#--#.....--#"
        ROW     "##--##-#-###"
        ROW     " #$$@$$$-#  "
        ROW     " #-----###  "
        ROW     " #######    "
        LEVEL_END
        LEVEL   10, 7                    ; 107: Microban 116
        ROW     "     #####"
        ROW     "   ###---#"
        ROW     "####.....#"
        ROW     "#-@$$$$$-#"
        ROW     "#-----#-##"
        ROW     "#####---# "
        ROW     "    ##### "
        LEVEL_END
        LEVEL   11, 10                    ; 108: Microban 117
        ROW     " #### #### "
        ROW     " #--###--##"
        ROW     " #------@-#"
        ROW     "##..###---#"
        ROW     "#------#--#"
        ROW     "#...#$--#-#"
        ROW     "#-##-$$-$-#"
        ROW     "#--$----###"
        ROW     "####--###  "
        ROW     "   ####    "
        LEVEL_END
        LEVEL   10, 10                    ; 109: Microban 118
        ROW     " #####    "
        ROW     "##---##   "
        ROW     "#--$--##  "
        ROW     "#-$-$--## "
        ROW     "###$#-.-##"
        ROW     "  #-#-.--#"
        ROW     " ##-##.--#"
        ROW     " #-@--.-##"
        ROW     " #---#--# "
        ROW     " ######## "
        LEVEL_END
        LEVEL   9, 10                    ; 110: Microban 119
        ROW     "  ###### "
        ROW     "  #----##"
        ROW     " ##-##--#"
        ROW     " #-$$-#-#"
        ROW     " #-@$-#-#"
        ROW     " #----#-#"
        ROW     "####-#--#"
        ROW     "#--...-##"
        ROW     "#-----## "
        ROW     "#######  "
        LEVEL_END
        LEVEL   11, 11                    ; 111: Microban 120
        ROW     "      #### "
        ROW     "#######--# "
        ROW     "#-$------##"
        ROW     "#-$#####--#"
        ROW     "#--@#--#--#"
        ROW     "##-##..---#"
        ROW     "#--#-..####"
        ROW     "#-$--###   "
        ROW     "#-$###     "
        ROW     "#--#       "
        ROW     "####       "
        LEVEL_END
        LEVEL   11, 11                    ; 112: Microban 121
        ROW     " ######    "
        ROW     " #-.--#    "
        ROW     "##$.#-#    "
        ROW     "#--*--#    "
        ROW     "#-..###    "
        ROW     "##$-# #####"
        ROW     "##-## #---#"
        ROW     "#--####-#-#"
        ROW     "#---@-$-$-#"
        ROW     "##--#-----#"
        ROW     " ##########"
        LEVEL_END
        LEVEL   15, 11                    ; 113: Microban 123
        ROW     "########       "
        ROW     "#------#       "
        ROW     "#-$-$$-########"
        ROW     "#####-@##.-.--#"
        ROW     "    #$--#-.---#"
        ROW     "    #---#.-.-##"
        ROW     "    #$#-##-#-# "
        ROW     "    #--------# "
        ROW     "    #--###--## "
        ROW     "    #--# ####  "
        ROW     "    ####       "
        LEVEL_END
        LEVEL   14, 9                    ; 114: Microban 124
        ROW     "##############"
        ROW     "#------#-----#"
        ROW     "#-$@$$-#-.-..#"
        ROW     "##-##-###-##-#"
        ROW     " #-#-------#-#"
        ROW     " #-#---#---#-#"
        ROW     " #-#########-#"
        ROW     " #-----------#"
        ROW     " #############"
        LEVEL_END
        LEVEL   13, 8                    ; 115: Microban 125
        ROW     "      #####  "
        ROW     "      #---## "
        ROW     "      #-$--# "
        ROW     "########-#@##"
        ROW     "#-.--#-$-$--#"
        ROW     "#--------$#-#"
        ROW     "#...#####---#"
        ROW     "#####   #####"
        LEVEL_END
        LEVEL   12, 7                    ; 116: Microban 126
        ROW     " ###########"
        ROW     "##.......--#"
        ROW     "#-$$$$$$$@-#"
        ROW     "#---#-#-#-##"
        ROW     "#-#-#-----# "
        ROW     "#---####### "
        ROW     "#####       "
        LEVEL_END
        LEVEL   10, 9                    ; 117: Microban 127
        ROW     "## ####   "
        ROW     "####--####"
        ROW     " #-$-$.--#"
        ROW     "##-#--.$-#"
        ROW     "#---##.###"
        ROW     "#--$--.-# "
        ROW     "#-@-#---# "
        ROW     "#--###### "
        ROW     "####      "
        LEVEL_END
        LEVEL   11, 8                    ; 118: Microban 128
        ROW     "  #########"
        ROW     "###---#---#"
        ROW     "#-*-$-.-.-#"
        ROW     "#---$-##-##"
        ROW     "####*#---# "
        ROW     " #--@--### "
        ROW     " #---###   "
        ROW     " #####     "
        LEVEL_END
        LEVEL   11, 8                    ; 119: Microban 129
        ROW     "  #########"
        ROW     "###-@-#---#"
        ROW     "#-*-$-*..-#"
        ROW     "#---$-#---#"
        ROW     "####*#--###"
        ROW     " #-----##  "
        ROW     " #---###   "
        ROW     " #####     "
        LEVEL_END
        LEVEL   12, 7                    ; 120: Microban 130
        ROW     "#####  #####"
        ROW     "#---####..-#"
        ROW     "#-$$$------#"
        ROW     "#---$#--..-#"
        ROW     "###-@#--##-#"
        ROW     "  #--##----#"
        ROW     "  ##########"
        LEVEL_END
        LEVEL   7, 11                    ; 121: Microban 131
        ROW     "#####  "
        ROW     "#---#  "
        ROW     "#-.-#  "
        ROW     "#.@.###"
        ROW     "##.#--#"
        ROW     "#--$--#"
        ROW     "#-$---#"
        ROW     "##$$--#"
        ROW     " #--###"
        ROW     " #--#  "
        ROW     " ####  "
        LEVEL_END
        LEVEL   10, 8                    ; 122: Microban 132
        ROW     "####      "
        ROW     "#-@###    "
        ROW     "#.*--#####"
        ROW     "#..#$$-$-#"
        ROW     "##-------#"
        ROW     " #-#-##--#"
        ROW     " #---#####"
        ROW     " #####    "
        LEVEL_END
        LEVEL   10, 8                    ; 123: Microban 133
        ROW     " #######  "
        ROW     " #--.-.###"
        ROW     " #-.-.-.-#"
        ROW     "###-####-#"
        ROW     "#--@$--$-#"
        ROW     "#--$$--$-#"
        ROW     "####---###"
        ROW     "   #####  "
        LEVEL_END
        LEVEL   12, 10                    ; 124: Microban 134
        ROW     "        ####"
        ROW     "#########--#"
        ROW     "#---##-$---#"
        ROW     "#--$---##--#"
        ROW     "###-#.-.#-##"
        ROW     "  #-#.-.#$##"
        ROW     "  #-#---#--#"
        ROW     "  #-@-$----#"
        ROW     "  #--#######"
        ROW     "  ####      "
        LEVEL_END
        LEVEL   11, 7                    ; 125: Microban 135
        ROW     "#######    "
        ROW     "#-----#####"
        ROW     "#-$$#@##..#"
        ROW     "#-#-------#"
        ROW     "#--$-#-#--#"
        ROW     "####-$--..#"
        ROW     "   ########"
        LEVEL_END
        LEVEL   9, 8                    ; 126: Microban 136
        ROW     " ####### "
        ROW     " #-----# "
        ROW     "##-###$##"
        ROW     "#.$---@-#"
        ROW     "#-..-#$-#"
        ROW     "#.##--$-#"
        ROW     "#----####"
        ROW     "######   "
        LEVEL_END
        LEVEL   13, 10                    ; 127: Microban 137
        ROW     "       ####  "
        ROW     "      ##--###"
        ROW     "####  #--$--#"
        ROW     "#--####-$-$-#"
        ROW     "#---..#-#$--#"
        ROW     "#--#---@--###"
        ROW     "##-#..#-###  "
        ROW     " #-##-#-#    "
        ROW     " #------#    "
        ROW     " ########    "
        LEVEL_END
        LEVEL   12, 11                    ; 128: Microban 138
        ROW     "  ####      "
        ROW     "###--#      "
        ROW     "#----###    "
        ROW     "#-#-.-.#    "
        ROW     "#-@-...#### "
        ROW     "#-#-#-#---##"
        ROW     "#---#-$$---#"
        ROW     "#####--$-$-#"
        ROW     "    ##$-#-##"
        ROW     "     #----# "
        ROW     "     ###### "
        LEVEL_END
        LEVEL   14, 9                    ; 129: Microban 140
        ROW     "######## #####"
        ROW     "#--#---###---#"
        ROW     "#------##-$--#"
        ROW     "#.#-@-##-$--##"
        ROW     "#.#---#-$--## "
        ROW     "#.#----$--##  "
        ROW     "#.-##-#####   "
        ROW     "##----#       "
        ROW     " ######       "
        LEVEL_END
        LEVEL   10, 9                    ; 130: Microban 141
        ROW     "  ########"
        ROW     "  #--#-.-#"
        ROW     "  #---.*.#"
        ROW     "  #--#-*-#"
        ROW     "####$##.##"
        ROW     "#------$-#"
        ROW     "#-$-##-$-#"
        ROW     "#---@#---#"
        ROW     "##########"
        LEVEL_END
        LEVEL   9, 9                    ; 131: Microban 142
        ROW     "  ####   "
        ROW     "  #--#   "
        ROW     "  #--####"
        ROW     "###$.$--#"
        ROW     "#--.@.--#"
        ROW     "#--$.$###"
        ROW     "####--#  "
        ROW     "   #--#  "
        ROW     "   ####  "
        LEVEL_END
        LEVEL   11, 11                    ; 132: Microban 145
        ROW     "   #####   "
        ROW     "   #-@-#   "
        ROW     "  ##---##  "
        ROW     "###.$$$.###"
        ROW     "#--$...$--#"
        ROW     "#--$.#.$--#"
        ROW     "#--$...$--#"
        ROW     "###.$$$.###"
        ROW     "  ##---##  "
        ROW     "   #---#   "
        ROW     "   #####   "
        LEVEL_END
        LEVEL   9, 9                    ; 133: Microban 146
        ROW     " ####### "
        ROW     "##--.--##"
        ROW     "#-.$$$.-#"
        ROW     "#-$.-.$-#"
        ROW     "#.$-@-$.#"
        ROW     "#-$.-.$-#"
        ROW     "#-.$$$.-#"
        ROW     "##--.--##"
        ROW     " ####### "
        LEVEL_END
        LEVEL   12, 10                    ; 134: Microban 147
        ROW     "       #####"
        ROW     "########---#"
        ROW     "#.---.--@#.#"
        ROW     "#--###-----#"
        ROW     "##-$--#----#"
        ROW     " #-$---#####"
        ROW     " #-$#--#    "
        ROW     " ##-#--#    "
        ROW     "  #---##    "
        ROW     "  #####     "
        LEVEL_END
        LEVEL   15, 7                    ; 135: Microban 148
        ROW     "###########    "
        ROW     "#--.--#---#    "
        ROW     "#-#.--@---#    "
        ROW     "#--#..#-#######"
        ROW     "##--##-$$-$-$-#"
        ROW     " ##-----------#"
        ROW     "  #############"
        LEVEL_END
        LEVEL   15, 8                    ; 136: Microban 150
        ROW     "     ####      "
        ROW     " #####--#      "
        ROW     " #-----$#######"
        ROW     "##-##-..#--...#"
        ROW     "#-$-$$#$--@---#"
        ROW     "#--------###--#"
        ROW     "#######--# ####"
        ROW     "      ####     "
        LEVEL_END
        LEVEL   12, 10                    ; 137: Microban 151
        ROW     "   ####     "
        ROW     "   #--#     "
        ROW     " ###--#     "
        ROW     "##--$-#     "
        ROW     "#---#-#     "
        ROW     "#-#$$-######"
        ROW     "#-#---#---.#"
        ROW     "#--$--@---.#"
        ROW     "###--####..#"
        ROW     "  ####  ####"
        LEVEL_END
        LEVEL   15, 9                    ; 138: Microban 152
        ROW     "###### ####    "
        ROW     "#-----#----#   "
        ROW     "#.##--#$##--#  "
        ROW     "#---#-----#--# "
        ROW     "#$--#-###--#--#"
        ROW     "#-#------#--#-#"
        ROW     "#-#-####--#-#-#"
        ROW     "#.-@----$-*-.-#"
        ROW     "###############"
        LEVEL_END
        LEVEL   13, 10                    ; 139: Microban 153
        ROW     "#############"
        ROW     "#.#-@#--#---#"
        ROW     "#.#$$---#-$-#"
        ROW     "#.#--#-$#---#"
        ROW     "#.#-$#--#-$##"
        ROW     "#.#--#-$#--# "
        ROW     "#.#-$#--#-$# "
        ROW     "#..--#-$---# "
        ROW     "#..--#--#--# "
        ROW     "############ "
        LEVEL_END
        LEVELS_END
