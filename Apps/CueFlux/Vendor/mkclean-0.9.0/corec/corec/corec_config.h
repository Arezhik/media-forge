#define CONFIG_DEBUGCHECKS
/* #undef CONFIG_DEBUG_LEAKS */
#define CONFIG_STDIO
/* #undef CONFIG_MULTITHREAD */
/* #undef CONFIG_SAFE_C */
/* #undef CONFIG_ZLIB */

#define CONFIG_UNICODE_BEST

#define HAVE_STDINT_H

#include "corec/confhelper.h"

#define COREC_PROJECT_VERSION T("1.0.0")
#define COREC_VERSION ((1 << 24) | (0 << 16) | 0)
