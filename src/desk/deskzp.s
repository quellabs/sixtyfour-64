; The desktop's zero page, in MAIN_ZP (tag.inc): self, the view being
; worked on; target, the view a group routine takes or gives; vector, for
; JMP (vector); and group.s's vector_tmp. Applications use the first
; three too (sdk/sixtyfour.inc).

        .include "tag.inc"

        .exportzp self, target, vector, vector_tmp

self            = MAIN_ZP
target          = MAIN_ZP + 2
vector          = MAIN_ZP + 4
vector_tmp      = MAIN_ZP_MORE

        .assert self = $0A && target = $0C && vector = $0E, error, "self moved"
