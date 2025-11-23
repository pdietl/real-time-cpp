SHELL        := $(shell command -v bash)
MAKEFILE_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))

TARGET      ?= ref_app
OUT_DIR     := out
BUILD_DIR   := $(OUT_DIR)/build
BACKUPS_DIR := $(OUT_DIR)/flash_backups
TRIPLE      ?= avr

AVR_FUSE_REGS := lfuse hfuse efuse lock

CMAKE_TOOLCHAIN_FILE := $(MAKEFILE_DIR)/$(TARGET)/cmake/gcc-toolchain.cmake

# $(call retry-cmd,<SHELL_CMD>[, <NUM_RETRIES> [, <TIMEOUT_IN_SECONDS_BETWEEN_TRIES>]])
retry-cmd = for ((i = 0; i < $(if $(2),$(2),5); ++i)); do $(1) && break; sleep $(if $(3),$(3),0.25); done

.PHONY: all build
all build: | $(BUILD_DIR)
	cmake -S $(TARGET) -B $(BUILD_DIR) -G Ninja \
		-DTRIPLE=$(TRIPLE) -DTARGET=$(TRIPLE) \
		-DCMAKE_EXPORT_COMPILE_COMMANDS=y \
		--toolchain $(CMAKE_TOOLCHAIN_FILE)
	cmake --build $(BUILD_DIR) -t $(TARGET)

.PHONY: flash
flash: flash-$(TRIPLE)

.PHONY: backup-flash
backup-flash: backup-flash-$(TRIPLE)

.PHONY: flash-avr
flash-avr:
	$(call retry-cmd,avrdude -c usbtiny -p m328p -U flash:w:$(BUILD_DIR)/$(TARGET).hex:i)

.PHONY: backup-flash-avr
backup-flash-avr: | $(BACKUPS_DIR)
	$(call retry-cmd,avrdude -c usbtiny -p m328p -U flash:r:$(BACKUPS_DIR)/avr-flash-backup.hex:i)

ifeq ($(TRIPLE),avr)

.PHONY: read-fuses
read-fuses:
	$(call retry-cmd,avrdude -c usbtiny -p m328p -qq $(foreach reg,$(AVR_FUSE_REGS),-U $(reg):r:-:h) | { echo $(foreach reg,$(AVR_FUSE_REGS),&& read && echo "$(reg)=$$REPLY"); }) 

endif

# Human-readable fuse parsing
.PHONY: decode-bootloader-fuse-bits
decode-bootloader-fuse-bits:
	@hfuse=$$(make -s read-fuses 2>&1 | grep '^hfuse=' | cut -d= -f2); \
	bootsz=$$(( ((hfuse >> 1) & 0x3) )); \
	size=$$((4096 >> bootsz)); \
	printf '%s' \
	  "Bootloader flash section " \
		"$$(bc -l <<< \
			"if ($$size < 1024) { \
				\"($$size B)\"; \
			} else {\
				scale=1; \
				print \"(\",$$size / 1024, \" KiB)\"; \
			}")"; \
	printf " @ 0x%04X-0x7FFF\n" "$$(( 0x8000 - size ))"; \
	[ $$(($$hfuse & 1)) -eq 0 ] && echo "Boot from: Bootloader" || echo "Boot from: Reset vector (0x0000)"

$(BUILD_DIR) $(BACKUPS_DIR):
	mkdir -p $@

.PHONY: clean clean-build
clean clean-build:
	$(RM) -r $(BUILD_DIR)

.PHONY: clean-flash-backups
clean-flash-backups:
	$(RM) -r $(BACKUPS_DIR)

.PHONY: clean-all
clean-all:
	$(RM) -r $(OUT_DIR)
