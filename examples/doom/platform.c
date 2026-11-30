// wasmCraft adapter for DoomGeneric. SPDX-License-Identifier: GPL-2.0-or-later
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "doomgeneric.h"
#include "doomkeys.h"
#include "i_video.h"

int wc_iwad_available(void);

#define WC_IMPORT(name) __attribute__((import_module("wc"), import_name(#name)))
WC_IMPORT(call) int wc_call(const char *, size_t, const char *, size_t, const char *, size_t);
WC_IMPORT(pull) int wc_pull(void);
WC_IMPORT(take) void wc_take(void *);

static char reply[512];

static void invoke(const char *device, const char *method, const char *args)
{
    int size = wc_call(device, strlen(device), method, strlen(method), args, strlen(args));
    if (size < 0 || (size_t)size >= sizeof(reply)) {
        reply[0] = 0;
        return;
    }
    wc_take(reply);
    reply[size] = 0;
}

static void message(const char *text)
{
    char args[384];
    snprintf(args, sizeof(args), "s%zu:%s", strlen(text), text);
    invoke("term", "write", args);
}

void DG_Init(void) { }

// Doom draws 320 x 200 palette indices for a 4:3 screen (its pixels are tall). Send them as they are,
// with the palette and the aspect: a fifth of the bytes of RGBA, and the client scales the image
// to 4:3 on the GPU instead of doubling every fifth row.
void DG_DrawFrame(void)
{
    enum { WIDTH = DOOMGENERIC_RESX, HEIGHT = DOOMGENERIC_RESY, PIXELS = WIDTH * HEIGHT, PALETTE = 256 * 3 };
    static char packet[64 + PIXELS + 64 + PALETTE + 64];
    char *at = packet;
    at += sprintf(at, "n%d;n%d;s%d:", WIDTH, HEIGHT, PIXELS);
    memcpy(at, DG_ScreenBuffer, PIXELS);
    at += PIXELS;
    at += sprintf(at, "{s7:palettes%d:", PALETTE);
    for (int i = 0; i < 256; i++) {
        *at++ = (char)colors[i].r;
        *at++ = (char)colors[i].g;
        *at++ = (char)colors[i].b;
    }
    at += sprintf(at, "s6:aspectn1.3333333333333333;}");
    wc_call("display", 7, "present", 7, packet, (size_t)(at - packet));
}

static unsigned char map_key(long key)
{
    switch (key) {
        case 87: case 265: return KEY_UPARROW;
        case 83: case 264: return KEY_DOWNARROW;
        case 65: case 263: return KEY_LEFTARROW;
        case 68: case 262: return KEY_RIGHTARROW;
        case 90: return KEY_STRAFE_L;
        case 67: return KEY_STRAFE_R;
        case 32: case 341: case 345: return KEY_FIRE;
        case 69: return KEY_USE;
        case 77: case 256: return KEY_ESCAPE;
        case 89: return 'y';
        case 78: return 'n';
        case 259: return KEY_BACKSPACE;
        case 257: return KEY_ENTER;
        case 258: return KEY_TAB;
        case 340: case 344: return KEY_RSHIFT;
        default: return key >= '0' && key <= '9' ? (unsigned char)key : 0;
    }
}

static struct { unsigned char key; int pressed; } keys[256];
static unsigned read_key, write_key;

int DG_GetKey(int *pressed, unsigned char *key)
{
    if (read_key == write_key)
        return 0;
    *pressed = keys[read_key].pressed;
    *key = keys[read_key].key;
    read_key = (read_key + 1) % 256;
    return 1;
}

uint32_t DG_GetTicksMs(void)
{
    invoke("os", "clock", "");
    return reply[0] == 'O' ? (uint32_t)(strtod(reply + 2, NULL) * 1000 + .5) : 0;
}

void DG_SleepMs(uint32_t ms)
{
    char args[48];
    snprintf(args, sizeof(args), "n%.3f;", ms / 1000.0);
    invoke("os", "startTimer", args);
    long timer = strtol(reply + 2, NULL, 10);
    for (;;) {
        int size = wc_pull();
        if (size < 0 || (size_t)size >= sizeof(reply))
            continue;
        wc_take(reply);
        reply[size] = 0;
        if (strncmp(reply, "s5:timern", 9) == 0 && strtol(reply + 9, NULL, 10) == timer)
            return;
        if (strcmp(reply, "s9:terminate") == 0)
            exit(0);
        int pressed = strncmp(reply, "s3:keyn", 7) == 0;
        int released = strncmp(reply, "s6:key_upn", 10) == 0;
        if (!pressed && !released)
            continue;
        unsigned char key = map_key(strtol(reply + (pressed ? 7 : 10), NULL, 10));
        unsigned next = (write_key + 1) % 256;
        if (key && next != read_key) {
            keys[write_key].key = key;
            keys[write_key].pressed = pressed;
            write_key = next;
        }
    }
}

void DG_SetWindowTitle(const char *title) { (void)title; }

void wc_main(void)
{
    if (!wc_iwad_available()) {
        message("Copy a Doom-compatible IWAD to /doom.wad.");
        return;
    }
    char *argv[] = {
        "doom", "-iwad", "/doom.wad", "-nosound", "-nomusic", "-noendoom",
        "-warp", "1", "1", "-skill", "2", NULL,
    };
    doomgeneric_Create((int)(sizeof(argv) / sizeof(argv[0]) - 1), argv);
    for (;;)
        doomgeneric_Tick();
}

// DoomGeneric may ask the platform to launch a music helper.
int system(const char *command) { (void)command; return -1; }

// Keep the libc shims inside the guest. The only file visible to Doom is the
// explicitly selected IWAD, read through the sandboxed wasmCraft filesystem.
unsigned char *wc_read_iwad(size_t *length)
{
    const char path[] = "s9:/doom.wad";
    int size = wc_call("fs", 2, "readFile", 8, path, sizeof(path) - 1);
    if (size <= 0 || size > 32 * 1024 * 1024 + 32)
        return NULL;
    char *data = malloc((size_t)size + 1);
    if (!data)
        return NULL;
    wc_take(data);
    data[size] = 0;
    char *end;
    unsigned long payload = data[0] == 'O' && data[1] == 's' ? strtoul(data + 2, &end, 10) : 0;
    if (payload < 12 || payload > 32 * 1024 * 1024 || *end != ':' ||
        (size_t)(data + size - end - 1) != payload || memcmp(end + 1, "IWAD", 4) != 0) {
        free(data);
        return NULL;
    }
    memmove(data, end + 1, payload);
    *length = payload;
    return (unsigned char *)data;
}

void wc_game_exit(unsigned status)
{
    if (status == 0)
        invoke("os", "reboot", "");
    __builtin_trap();
}
