SECTIONS {
  .cramhits ALIGN(4096) (NOLOAD) : {
    dc_start = .;
    . += 4096;
    dc_first = .;
    KEEP(*(dc_hits))
    dc_last = .;
    . = ALIGN(4096);
    dc_stop = .;
  }
}
INSERT AFTER .bss;
