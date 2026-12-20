#ifndef ANNOTE_CORE_H
#define ANNOTE_CORE_H

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    char *ptr;
} AnnoteStr;

typedef struct {
    uint8_t *ptr;
    size_t len;
    size_t cap;
} AnnoteBytes;

void annote_free_str(AnnoteStr s);
void annote_free_bytes(AnnoteBytes b);
AnnoteStr annote_core_version(void);

#include "annote_rules.h"
#include "annote_vault.h"
#include "annote_picture.h"

#ifdef __cplusplus
}
#endif

#endif /* ANNOTE_CORE_H */
