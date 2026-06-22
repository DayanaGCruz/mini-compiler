# C-Minus -> MIPS compiler.
#
# Sources live in src/. Everything generated (Flex/Bison output, object files,
# auto-dependency files) is written to build/; only the final binary lands at
# the repo root. Run `make` to build, `make test` to run the suite, `make clean`
# to wipe all generated files.

CC       := gcc
LEX      := flex
YACC     := bison

SRC_DIR   := src
BUILD_DIR := build
TARGET    := minicompiler

# CPPFLAGS holds include paths so it survives a `make CFLAGS=...` override
# (e.g. CI builds with -Werror). DEPFLAGS emits .d files for header tracking.
CPPFLAGS := -I$(SRC_DIR) -I$(BUILD_DIR)
CFLAGS   := -g -Wall
DEPFLAGS := -MMD -MP

# Hand-written translation units (compiled from src/).
SOURCES := main.c ast.c symtab.c codegen.c tac.c errors.c
OBJECTS := $(addprefix $(BUILD_DIR)/,$(SOURCES:.c=.o))

# Flex/Bison generated translation units (compiled from build/).
GEN_OBJECTS := $(BUILD_DIR)/parser.tab.o $(BUILD_DIR)/lex.yy.o

ALL_OBJECTS := $(GEN_OBJECTS) $(OBJECTS)

all: $(TARGET)

$(TARGET): $(ALL_OBJECTS)
	$(CC) $(CFLAGS) -o $@ $^

# Bison generates the parser and the token header consumed by the scanner.
$(BUILD_DIR)/parser.tab.c $(BUILD_DIR)/parser.tab.h: $(SRC_DIR)/parser.y | $(BUILD_DIR)
	$(YACC) -d -o $(BUILD_DIR)/parser.tab.c $<

# Flex needs Bison's token header to exist first.
$(BUILD_DIR)/lex.yy.c: $(SRC_DIR)/scanner.l $(BUILD_DIR)/parser.tab.h | $(BUILD_DIR)
	$(LEX) -o $@ $<

# Compile hand-written sources.
$(BUILD_DIR)/%.o: $(SRC_DIR)/%.c | $(BUILD_DIR)
	$(CC) $(CPPFLAGS) $(CFLAGS) $(DEPFLAGS) -c $< -o $@

# Compile generated sources (explicit rules take precedence over the pattern).
$(BUILD_DIR)/parser.tab.o: $(BUILD_DIR)/parser.tab.c
	$(CC) $(CPPFLAGS) $(CFLAGS) $(DEPFLAGS) -c $< -o $@

$(BUILD_DIR)/lex.yy.o: $(BUILD_DIR)/lex.yy.c
	$(CC) $(CPPFLAGS) $(CFLAGS) $(DEPFLAGS) -c $< -o $@

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

# Build, then compile and run every sample, diffing output against its
# .expected baseline. Requires `spim` on PATH.
test: $(TARGET)
	tests/run_tests.sh

# Run the diagnostic (negative) tests: programs that must be rejected with a
# specific message, plus the optimizer/runtime-guard demos that must compile.
# No simulator required.
test-negative: $(TARGET)
	negative-tests/run_negative_tests.sh

clean:
	rm -rf $(BUILD_DIR) $(TARGET) *.s

# Pull in auto-generated header dependencies (ignored if absent).
-include $(ALL_OBJECTS:.o=.d)

.PHONY: all clean test test-negative
