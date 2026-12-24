# Host-side checks. Does not flash, does not touch NeoRV32.
CC ?= gcc
CFLAGS ?= -O2 -Wall -Wextra -std=c11

.PHONY: all test clean

all: test

tests/test_unpack: tests/test_unpack.c
	$(CC) $(CFLAGS) -o $@ tests/test_unpack.c

tests/test_d3xx_conf: tests/test_d3xx_conf.c
	$(CC) $(CFLAGS) -o $@ tests/test_d3xx_conf.c

test: tests/test_unpack tests/test_d3xx_conf
	./tests/test_unpack
	./tests/test_d3xx_conf
	sh tests/test_scan_strings.sh
	sh tests/test_decoder_path.sh
	sh tests/test_toolbar_icons.sh
	sh tests/test_pvla_trigger.sh
	python3 tests/mk_counter_sr.py session/counter.sr
	python3 -m py_compile overlay/decoders/pvla_counter/pd.py overlay/decoders/pvla_counter/__init__.py
	python3 -m py_compile pvla-trigger/pvla_trigger_recipe.py pvla-trigger/pvla_trigger_match.py pvla-trigger/pvla_trigger_applet.py

clean:
	rm -f tests/test_unpack tests/test_d3xx_conf
