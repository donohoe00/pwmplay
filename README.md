# pwmplay
Utility for playing audio samples on the PC Speaker under DOS, using PWM (Pulse Width Modulation)

Based on UberPWM (https://github.com/jinshin/UberPWM) which in turn was based on the MUSHROOM.COM PC speaker demo.
### Example Usage
```shell
pwmplay newmush.bin
```
Press a key at any time to interrupt playback.

If you suspect NMI interrupts are interfering with playback, you can disable NMI by running the utility as follows:
```shell
pwmplay n newmush.bin
```
### Compatibility
This utility is intended to run on a wide variety of PC hardware and emulators.  It has been tested on an 8088-based XT clone running at 4.77Mhz, in addition to several emulators. It is known to not work on the Sharp PC7000.
This machine does not have a standard 8253 PIT, but rather a custom implementation of the timer functionality.  It is a requirement that PIT Mode 0 is implemented correctly in order for this utility to function.

### Creating samples for playback
The included Python script generates samples for playback with the utility, from standard media files.  The included sample clip was created as follows:
```shell
python mkpwm.py newmush.mp4 newmush.bin
```
### Building the utility
The provided Makefile can be used to build the utility under Linux, using the OpenWatcom compiler. Only the 16-bit variant of the compiler is required. Set the WATCOM environment variable to point to the
compiler install location, then type 'make' to build.

A Makefile rule is included to 'inject' the compiled binary into a disk image.  It was tested with 360K floppy disk images in FAT12 format.
