/* A C face for libmythes (a C++ library), so Vala can look words up in a MyThes thesaurus. */
#ifndef OC_THESAURUS_H
#define OC_THESAURUS_H

#ifdef __cplusplus
extern "C" {
#endif

typedef struct OcThesaurus OcThesaurus;

/* Opens a MyThes index (.idx) and data (.dat) file pair; NULL when they cannot be read. */
OcThesaurus *oc_thesaurus_open (const char *idx_path, const char *dat_path);

/* The senses of `word` as a UTF-8 JSON array [{"pos": "(noun)", "synonyms": ["…"]}], or NULL when the word has no
 * entry. Free with g_free. */
char *oc_thesaurus_lookup (OcThesaurus *thesaurus, const char *word);

void oc_thesaurus_free (OcThesaurus *thesaurus);

#ifdef __cplusplus
}
#endif

#endif
