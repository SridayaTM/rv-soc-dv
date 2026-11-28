ICARUS_BIN_DIR ?= /usr/bin
SIM ?= icarus
TOPLEVEL_LANG = verilog
VERILOG_SOURCES = $(shell pwd)/../../../rtl/uart/sync_fifo.v

# cocotb 2.x names
COCOTB_TOPLEVEL = sync_fifo
COCOTB_TEST_MODULES = test_fifo
# cocotb 1.x names
TOPLEVEL = sync_fifo
MODULE = test_fifo

include $(shell cocotb-config --makefiles)/Makefile.sim
