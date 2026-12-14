// SPDX-License-Identifier: GPL-2.0-only
/* Test the real driver's I/O protocol against a fake IT5570E. */
#include <assert.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

typedef uint8_t u8;
typedef uint16_t u16;
#define DEFINE_MUTEX(name) int name
#define guard(type) (void)
#define HZ 100
#define time_after_eq(a, b) ((a) >= (b))
static unsigned long jiffies;
static bool busy, claimed, entered, torn;
static unsigned int claims, reads, config_step;
static u8 reg, sel, hi, lo;
static u16 chip = 0x5570;
static u8 ec[65536];

static bool request_region(unsigned int port, int len, const char *name)
{
	assert(port == 0x4e && len == 2 && !claimed && !entered);
	claims++;
	claimed = !busy;
	return claimed;
}

static void release_region(unsigned int port, int len)
{
	assert(port == 0x4e && len == 2 && claimed && !entered);
	claimed = false;
}

static void outb(u8 value, unsigned int port)
{
	static const u8 enter[] = { 0x87, 1, 0x55, 0xaa };

	assert(claimed);
	if (!entered) {
		assert(port == 0x4e && value == enter[config_step++]);
		if (config_step == sizeof(enter)) {
			entered = true;
			config_step = 0;
		}
	} else if (port == 0x4e) {
		reg = value;
	} else {
		assert(port == 0x4f);
		if (reg == 2 && value == 2)
			entered = false;
		else if (reg == 0x2e)
			sel = value;
		else if (reg == 0x2f && sel == 0x11)
			hi = value;
		else if (reg == 0x2f && sel == 0x10)
			lo = value;
		else
			assert(0 && "unexpected write to Super I/O or EC data");
	}
}

static u8 inb(unsigned int port)
{
	u16 addr = (hi << 8) | lo;

	assert(entered && port == 0x4f);
	if (reg == 0x20)
		return chip >> 8;
	if (reg == 0x21)
		return chip & 0xff;
	assert(reg == 0x2f && sel == 0x12);
	assert(addr == 0x298 || addr == 0x299 || addr == 0x77d || addr == 0x1805);
	reads++;
	if (torn && addr == 0x299)
		ec[0x298]++;
	return ec[addr];
}

#include "sample.inc"

int main(void)
{
	struct m5_sample s;

	busy = true;
	assert(m5_get(&s) == -EBUSY && !claimed);
	busy = false;
	chip = 0x5571;
	assert(m5_get(&s) == -ENODEV && !claimed && !reads);
	chip = 0x5570;
	assert(m5_get(&s) == -EIO && !claimed);
	ec[0x77d] = 5;
	ec[0x1805] = 118;
	ec[0x298] = 0x0d;
	ec[0x299] = 0x48;
	assert(!m5_get(&s) && s.rpm == 3400 && s.level == 5 && s.duty == 118);
	assert(!m5_get(&s) && claims == 4 && !claimed);
	jiffies += HZ;
	torn = true;
	assert(m5_get(&s) == -EAGAIN && !claimed);
	torn = false;
	ec[0x298] = ec[0x299] = 255;
	assert(m5_get(&s) == -EIO && !claimed);
	ec[0x298] = ec[0x299] = 0;
	assert(!m5_get(&s) && !s.rpm && !claimed);
	return 0;
}
