# SPDX-License-Identifier: GPL-2.0-only
# Convenience wrapper for manual builds; kbuild itself reads Kbuild.
#   make            build for the running kernel
#   make KVER=7.0.0-48-generic
KVER ?= $(shell uname -r)
KDIR ?= /lib/modules/$(KVER)/build

all:
	./prepare.sh $(KVER)
	$(MAKE) -C $(KDIR) M=$(CURDIR) modules

clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) clean
	rm -rf work

.PHONY: all clean
