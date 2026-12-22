; The desktop's zero page, in MAIN_ZP (tag.inc): self, the view being
; worked on; target, the view a group routine takes or gives; vector, for
; JMP (vector); and group.s's vector_tmp. Applications use the first
; three too (sdk/sixtyfour.inc). The desktop has up to PROGRAM_ZP.

        .include "tag.inc"

        .exportzp self, target, vector, vector_tmp

self            = MAIN_ZP
target          = MAIN_ZP + 2
vector          = MAIN_ZP + 4
vector_tmp      = MAIN_ZP + 6

        .assert self = $60 && target = $62 && vector = $64, error, "self moved"
        .assert vector_tmp + 2 <= PROGRAM_ZP, error, "the desktop's zero page is full"
