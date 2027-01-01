# Makefile for building on Linux

export WATCOM ?= ${HOME}/watcom
export INCLUDE=${WATCOM}/h

pwmplay.exe: main.o pwm.o nmi.o
	PATH=${WATCOM}/binl64 ${WATCOM}/binl64/wlink op q system dos file { $^ } name $@

%.o: %.asm
	PATH=${WATCOM}/binl64 ${WATCOM}/binl64/wasm -zq $<

%.o: %.c
	PATH=${WATCOM}/binl64 ${WATCOM}/binl64/wcl -zq -c $<

# Rule for injecting the built binary into a floppy disk image
.PHONY: install
install: pwmplay.exe
	sudo mount -o loop,uid=${USER} Disk01.img ${HOME}/dos
	cp mushroom.ovl $< ${HOME}/dos
	sync
	sudo umount ${HOME}/dos

clean:
	rm -f main.o pwm.o nmi.o pwmplay.exe
