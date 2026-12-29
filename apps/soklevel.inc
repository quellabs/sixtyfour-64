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
; In memory a level is its width, its height, how many bytes follow, and
; the tiles row by row, 3 bits each, from bit 7 down.

IN_OUTSIDE      = 0
IN_FLOOR        = 1
IN_GOAL         = 2
IN_WALL         = 3
IN_CRATE        = 4
IN_HOME         = 5             ; a crate on a goal
IN_PLAYER       = 6
IN_PLAYER_GOAL  = 7

.macro LEVEL ww, hh
        .byte   ww, hh, (ww * hh * 3 + 7) / 8
        level_w .set ww
        level_h .set hh
        level_bits .set 0
        level_free .set 8       ; bits still free in the byte
.endmacro
.macro ROW tiles
        .assert .strlen(tiles) = level_w, error, "a row is as wide as its level"
        level_h .set level_h - 1
        .repeat .strlen(tiles), n
        .if .strat(tiles, n) = ' '
        level_tile .set IN_OUTSIDE
        .elseif .strat(tiles, n) = '-'
        level_tile .set IN_FLOOR
        .elseif .strat(tiles, n) = '.'
        level_tile .set IN_GOAL
        .elseif .strat(tiles, n) = '#'
        level_tile .set IN_WALL
        .elseif .strat(tiles, n) = '$'
        level_tile .set IN_CRATE
        .elseif .strat(tiles, n) = '*'
        level_tile .set IN_HOME
        .elseif .strat(tiles, n) = '@'
        level_tile .set IN_PLAYER
        .elseif .strat(tiles, n) = '+'
        level_tile .set IN_PLAYER_GOAL
        .else
        .error  "no such tile"
        .endif
        .if level_free > 3
        level_free .set level_free - 3
        level_bits .set level_bits | (level_tile << level_free)
        .else
        .byte   level_bits | (level_tile >> (3 - level_free))
        level_free .set level_free + 5
        level_bits .set (level_tile << level_free) & $FF
        .endif
        .endrepeat
.endmacro
.macro LEVEL_END
        .assert level_h = 0, error, "a level has as many rows as it says"
        .if level_free < 8
        .byte   level_bits
        .endif
.endmacro

LEVELS          = 139

levels:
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
