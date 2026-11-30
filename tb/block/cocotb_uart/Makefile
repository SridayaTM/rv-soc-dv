ICARUS_BIN_DIR ?= /usr/bin
SIM ?= icarus
TOPLEVEL_LANG = verilog

RTL = $(shell pwd)/../../../rtl/uart
VERILOG_SOURCES = $(RTL)/sync_fifo.v $(RTL)/baud_gen.v $(RTL)/uart_tx.v \
                  $(RTL)/uart_rx.v $(RTL)/uart_apb.v

# cocotb 2.x names
COCOTB_TOPLEVEL = uart_apb
COCOTB_TEST_MODULES = test_uart_apb
# cocotb 1.x names
TOPLEVEL = uart_apb
MODULE = test_uart_apb

include $(shell cocotb-config --makefiles)/Makefile.sim
