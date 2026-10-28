# Build for the iiSU OS native Win32 layer.
#
# CC defaults to the system compiler. To build with a self-contained toolchain
# instead:
#
#   make CC="zig cc"
#
# which is how M0 was first built, on a machine with no system compiler.

CC ?= cc
CFLAGS ?= -std=c11 -O2 -g -Wall -Wextra -Wpedantic -Wshadow -Wvla \
          -Wstrict-prototypes -Werror
CPPFLAGS += -D_GNU_SOURCE -Isrc
LDFLAGS ?=

BUILD_DIR := build
BIN := $(BUILD_DIR)/iisu-win32
SRC := src/main.c src/pefile.c src/loader.c
OBJ := $(patsubst src/%.c,$(BUILD_DIR)/%.o,$(SRC))
DEP := $(OBJ:.o=.d)

.PHONY: all clean test fixtures

all: $(BIN)

$(BIN): $(OBJ)
	$(CC) $(CFLAGS) -o $@ $(OBJ) $(LDFLAGS)

$(BUILD_DIR)/%.o: src/%.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) $(CPPFLAGS) -MMD -MP -c -o $@ $<

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

fixtures:
	python3 tools/make-test-pe.py --outdir fixtures --verify

test: $(BIN) fixtures
	bash tests/run-tests.sh

clean:
	rm -rf $(BUILD_DIR)

-include $(DEP)
