#include <stdio.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <stdarg.h>
#include <malloc.h>
#include <conio.h>
#include <time.h>
#include <sys/timeb.h>
#include <dos.h>
#include <conio.h>

extern uint16_t pwm_play(uint16_t *chunk_list,
uint16_t chunk_array_words, uint16_t disable_nmi);

// Chunks must be less than 32K since a 16 bit register counts interrupts
// (and there are two samples per interrupt).  Chunk size must be further
// reduced by the size of the structure the allocator uses per allocation
// for its tracking structure.  Otherwise, the allocator will waste memory
// since it will only allocate a single 32K from each 64K segment, and
// waste the rest.
#define MAX_CHUNK_SIZE  (32*1024-32)

// Larger samples need to be split into chunks <= MAX_CHUNK_SIZE
#define MAX_CHUNKS  20      // Up to ~640K
#pragma pack(push, 1)
typedef struct {
    uint16_t segment, offset, num_interrupts;
} chunk_desc_t;
#pragma pack(pop)

static chunk_desc_t chunk_list[MAX_CHUNKS+1];

static int
load_sample(const char *fname, int verbose)
{
    unsigned        i, chunk_size, num_chunks;
    int             chunks_allocated = 0, chunks_read = 0;
    unsigned        bytes_read;
    uint32_t        sample_size, bytes_allocated = 0, bytes_left;
    uint8_t         far *ptr;
    int             fd;
    chunk_desc_t    *pd = &chunk_list[MAX_CHUNKS-1];

    if (_dos_open(fname, O_RDONLY|O_BINARY, &fd) != 0) {
        perror(fname);
        exit(1);
    }

    sample_size = lseek(fd, 0, SEEK_END);
    lseek(fd, 0L, SEEK_SET);

    num_chunks = (sample_size+MAX_CHUNK_SIZE-1)/MAX_CHUNK_SIZE;

    // If the sample file really is that big, just play some of it.
    if (num_chunks > MAX_CHUNKS) {
        num_chunks = MAX_CHUNKS;
    }

    bytes_left = sample_size;

    for (i = 0; i < num_chunks; i++) {
        if (bytes_left > MAX_CHUNK_SIZE) {
            chunk_size = MAX_CHUNK_SIZE;
        } else {
            chunk_size = bytes_left;
        }

        ptr = _fmalloc(chunk_size);
        if (ptr == NULL) {
            break;
        }

        chunks_allocated++;

        if (_dos_read(fd, ptr, chunk_size, &bytes_read) != 0) {
            perror("read");
            break;
        }

        if (bytes_read > 0) {
            pd->segment = FP_SEG(ptr);
            pd->offset = FP_OFF(ptr);
            // Number of interrupts needed to play this chunk
            pd->num_interrupts = bytes_read*2-1;

            chunks_read++;
            bytes_allocated += chunk_size;
            bytes_left -= chunk_size;

            // The descriptors go in the array in reverse order, since
            // pushing them on the stack will re-reverse them.
            pd--;
        }

        if (bytes_read < chunk_size) {
            fprintf(stderr, "Short read\n");
            break;
        }
    }

    if (chunks_allocated == 0) {
        fprintf(stderr, "Insufficient memory\n");
        exit(1);
    }
    if (chunks_read < 1) {
        exit(1);
    }
    if (chunks_allocated < num_chunks &&
      chunks_allocated == chunks_read) {
        fprintf(stderr, "WARNING: Could only allocate memory "
          "for %ld samples out of %ld\n", bytes_allocated, sample_size);
    }

    // List terminator
    pd->num_interrupts = 0;

    _dos_close(fd);

    if (verbose) {
        printf("Playing %s (%ld samples, %d chunks)\n",
          fname, bytes_allocated, chunks_read);
    }

    return chunks_read;
}

static void
usage(const char *progname)
{
    fprintf(stderr, "Usage: %s [options] <sample_file>\n", progname);
    fprintf(stderr, "\nOptions:\n");
    fprintf(stderr, "  n: Disable NMI\n");
    fprintf(stderr, "  v: Verbose\n");
    exit(1);
}

int
main(int argc, char **argv)
{
    int num_chunks;
    uint16_t *ptr, rc;
    struct timeb tb;
    uint64_t start, end;
    int aidx = 1;
    int verbose = 0, disable_nmi = 0;

    ftime(&tb);
    start = (uint64_t)tb.time * 1000 + tb.millitm;

    if (argc != 2 && argc != 3) {
        usage(argv[0]);
    }

    if (argc == 3) {
        int i = 0;
        const char *c = &argv[1][0];
        if (*c == '-' || *c == '/') {
            // Accept conventional switch characters
            c++;
        }
        while (*c != '\0') {
            switch (*c) {
                case 'n':
                    disable_nmi = 1;
                    break;
                case 'v':
                    verbose = 1;
                    break;
                default:
                    usage(argv[0]);
                    break;
            }
            c++;
        }
        aidx++;
    }

    num_chunks = load_sample(argv[aidx], verbose);

    ftime(&tb);
    end = (uint64_t)tb.time * 1000 + tb.millitm;

    // Make sure the user has had time to release the enter key, so that
    // the break code isn't misinterpreted as a key press, resulting in
    // early exit after playing the first chunk.
    //
    // We don't attempt "proper" handling of keystrokes while playing
    // the sample, since we don't want to interfere with playback, or
    // risk breakage on some systems.
    //
    // There will be no additional delay if loading from slow media
    // (e.g. floppy), while on faster systems (e.g. emulators) there will
    // be an additional delay of up to 250ms.
    if (end-start < 250) {
        delay(250-(end-start));
    }

    rc = pwm_play((uint16_t *)&chunk_list[MAX_CHUNKS-num_chunks-1],
      (num_chunks+1)*3, disable_nmi);

    if (verbose && rc != 0) {
        fprintf(stderr, "Exiting early due to pressed key\n");
    }

    // Swallow pending keypresses
    while (kbhit()) {
        getch();
    }

    return 0;
}
