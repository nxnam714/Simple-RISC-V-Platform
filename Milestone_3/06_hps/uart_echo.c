#define _DEFAULT_SOURCE

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <termios.h>
#include <unistd.h>

static volatile sig_atomic_t stopping;

static void on_signal(int signal_number)
{
    (void)signal_number;
    stopping = 1;
}

static int open_uart(const char *path)
{
    struct termios settings;
    int fd = open(path, O_RDWR | O_NOCTTY | O_CLOEXEC);

    if (fd < 0) {
        perror("open UART");
        return -1;
    }
    if (tcgetattr(fd, &settings) != 0) {
        perror("tcgetattr");
        close(fd);
        return -1;
    }

    cfmakeraw(&settings);
    settings.c_cflag &= ~(CSIZE | PARENB | CSTOPB);
    settings.c_cflag |= CS8 | CLOCAL | CREAD;
#ifdef CRTSCTS
    settings.c_cflag &= ~CRTSCTS;
#endif
    settings.c_cc[VMIN] = 1;
    settings.c_cc[VTIME] = 0;

    if (cfsetispeed(&settings, B115200) != 0 ||
        cfsetospeed(&settings, B115200) != 0 ||
        tcsetattr(fd, TCSANOW, &settings) != 0) {
        perror("configure UART");
        close(fd);
        return -1;
    }

    return fd;
}

static int write_all(int fd, const unsigned char *data, size_t length)
{
    while (length > 0) {
        ssize_t written = write(fd, data, length);
        if (written < 0 && errno == EINTR) {
            if (stopping) return 0;
            continue;
        }
        if (written <= 0) {
            if (written < 0) perror("write UART");
            else fprintf(stderr, "UART write returned no data\n");
            return -1;
        }
        data += written;
        length -= (size_t)written;
    }
    return 0;
}

int main(int argc, char **argv)
{
    unsigned char buffer[256];
    struct sigaction action = {0};
    int fd;

    if (argc != 2) {
        fprintf(stderr, "Usage: %s UART_DEVICE\n", argv[0]);
        return EXIT_FAILURE;
    }

    action.sa_handler = on_signal;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGINT, &action, NULL) != 0 ||
        sigaction(SIGTERM, &action, NULL) != 0) {
        perror("sigaction");
        return EXIT_FAILURE;
    }

    fd = open_uart(argv[1]);
    if (fd < 0) return EXIT_FAILURE;
    fprintf(stderr, "UART echo ready on %s at 115200 8N1; press Ctrl-C to stop.\n", argv[1]);

    while (!stopping) {
        ssize_t count = read(fd, buffer, sizeof(buffer));
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) {
            perror("read UART");
            close(fd);
            return EXIT_FAILURE;
        }
        if (count > 0 && write_all(fd, buffer, (size_t)count) != 0) {
            close(fd);
            return EXIT_FAILURE;
        }
    }

    close(fd);
    return EXIT_SUCCESS;
}
