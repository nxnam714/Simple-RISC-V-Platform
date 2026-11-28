#define _DEFAULT_SOURCE

#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <unistd.h>

enum {
    LINE_CAPACITY = 256,
    STATUS_OK = 0,
    STATUS_DIV0 = 1
};

static volatile sig_atomic_t stopping;

static void on_signal(int signal_number)
{
    (void)signal_number;
    stopping = 1;
}

static void print_usage(const char *program)
{
    fprintf(stderr, "Usage: %s --uart DEVICE\n", program);
}

static const char *parse_uart_path(int argc, char **argv)
{
    if (argc == 2) return argv[1];
    if (argc == 3 && strcmp(argv[1], "--uart") == 0) return argv[2];
    return NULL;
}

static int configure_uart(const char *path)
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
    settings.c_iflag &= ~(IXON | IXOFF | IXANY);
    settings.c_cc[VMIN] = 1;
    settings.c_cc[VTIME] = 0;

    if (cfsetispeed(&settings, B115200) != 0 ||
        cfsetospeed(&settings, B115200) != 0 ||
        tcsetattr(fd, TCSANOW, &settings) != 0) {
        perror("configure UART");
        close(fd);
        return -1;
    }
    tcflush(fd, TCIOFLUSH);
    return fd;
}

static bool parse_request(char *line, int32_t *operand_a, int32_t *operand_b, uint32_t *operation)
{
    char *save = NULL;
    char *tokens[4];
    size_t count = 0;
    long values[3];

    for (char *token = strtok_r(line, " \t\r\n", &save);
         token != NULL;
         token = strtok_r(NULL, " \t\r\n", &save)) {
        if (count == 4) return false;
        tokens[count++] = token;
    }
    if (count != 3) return false;

    for (size_t index = 0; index < 3; ++index) {
        char *end = NULL;
        errno = 0;
        values[index] = strtol(tokens[index], &end, 10);
        if (errno != 0 || end == tokens[index] || *end != '\0') return false;
    }
    if (values[0] < -128 || values[0] > 127 ||
        values[1] < -128 || values[1] > 127 ||
        values[2] < 0 || values[2] > 3) return false;

    *operand_a = (int32_t)values[0];
    *operand_b = (int32_t)values[1];
    *operation = (uint32_t)values[2];
    return true;
}

static bool uart_write_all(int fd, const char *text)
{
    size_t remaining = strlen(text);
    while (remaining > 0) {
        ssize_t written = write(fd, text, remaining);
        if (written < 0 && errno == EINTR) {
            if (stopping) return false;
            continue;
        }
        if (written <= 0) {
            if (written < 0) perror("write UART");
            else fprintf(stderr, "UART write returned no data\n");
            return false;
        }
        text += written;
        remaining -= (size_t)written;
    }
    return true;
}

static int read_uart_line(int fd, char *line, size_t capacity)
{
    size_t length = 0;
    bool overflow = false;

    for (;;) {
        char byte;
        ssize_t count = read(fd, &byte, 1);
        if (count < 0 && errno == EINTR) {
            if (stopping) return -1;
            continue;
        }
        if (count <= 0) {
            if (count < 0) perror("read UART");
            return -1;
        }
        if (byte == '\n') {
            line[length] = '\0';
            return overflow ? 0 : 1;
        }
        if (!overflow) {
            if (length + 1 < capacity) line[length++] = byte;
            else overflow = true;
        }
    }
}

static bool process_line(char *line, int uart_fd, uint32_t *sequence)
{
    int32_t operand_a;
    int32_t operand_b;
    int32_t result = 0;
    uint32_t operation;
    uint32_t status = STATUS_OK;

    if (!parse_request(line, &operand_a, &operand_b, &operation)) {
        fprintf(stderr, "rejected malformed or out-of-range UART request\n");
        return uart_write_all(uart_fd, "ERR expected: A B OP (signed 8-bit A/B, OP 0..3)\n");
    }

    switch (operation) {
    case 0:
        result = operand_a + operand_b;
        break;
    case 1:
        result = operand_a - operand_b;
        break;
    case 2:
        result = operand_a * operand_b;
        break;
    case 3:
        if (operand_b == 0) {
            status = STATUS_DIV0;
        } else {
            result = operand_a / operand_b;
        }
        break;
    default:
        return false;
    }

    ++*sequence;
    if (*sequence == 0) ++*sequence;

    char response[64];
    int length = snprintf(response, sizeof(response),
                          "OK %" PRIu32 " %" PRIu32 " %" PRId32 "\n",
                          *sequence, status, result);
    if (length < 0 || (size_t)length >= sizeof(response)) {
        fprintf(stderr, "failed to format UART result response\n");
        return false;
    }
    return uart_write_all(uart_fd, response);
}

int main(int argc, char **argv)
{
    const char *uart_path = parse_uart_path(argc, argv);
    char line[LINE_CAPACITY];
    uint32_t sequence = 0;
    struct sigaction action;
    int uart_fd;
    int exit_code = EXIT_SUCCESS;

    memset(&action, 0, sizeof(action));
    if (uart_path == NULL) {
        print_usage(argv[0]);
        return EXIT_FAILURE;
    }

    action.sa_handler = on_signal;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGINT, &action, NULL) != 0 ||
        sigaction(SIGTERM, &action, NULL) != 0) {
        perror("sigaction");
        return EXIT_FAILURE;
    }

    uart_fd = configure_uart(uart_path);
    if (uart_fd < 0) return EXIT_FAILURE;
    fprintf(stderr, "HPS calculator ready on %s at 115200 8N1; press Ctrl-C to stop.\n",
            uart_path);

    while (!stopping) {
        int line_status = read_uart_line(uart_fd, line, sizeof(line));
        if (line_status < 0) {
            if (!stopping) exit_code = EXIT_FAILURE;
            break;
        }
        if (line_status == 0) {
            (void)uart_write_all(uart_fd, "ERR request line too long\n");
            fprintf(stderr, "discarded overlong UART line\n");
            continue;
        }
        if (!process_line(line, uart_fd, &sequence) && !stopping) {
            fprintf(stderr, "failed to process UART request or send response\n");
        }
    }

    close(uart_fd);
    return exit_code;
}
