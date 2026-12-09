#ifndef CRESOLV_H
#define CRESOLV_H

// Looks up the TXT records of `name` with the system resolver and writes the
// raw DNS response to `answer`.
//
// `res_query` is a macro in both glibc and Apple's libresolv, so Swift cannot
// call it directly. This wrapper is the only part of the lookup written in C;
// the response is parsed in Swift.
//
// Returns the length of the response, or -1 with the resolver's h_errno in
// `*herror`.
int swift_atproto_res_query_txt(const char *name, unsigned char *answer, int answer_length, int *herror);

#endif
