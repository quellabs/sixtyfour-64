; For unit tests that link both the REU driver (ext/reu.s) and DECIMAL,
; which export the same name: the driver under names of its own.

.define entries reu_entries
.define units reu_units
.define init_table reu_init_table
.define dma reu_dma_jmp
        .include "../ext/reu.s"
