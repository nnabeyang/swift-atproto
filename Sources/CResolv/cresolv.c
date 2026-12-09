#include "cresolv.h"

#include <arpa/nameser.h>
#include <netdb.h>
#include <netinet/in.h>
#include <resolv.h>
#include <sys/types.h>

int swift_atproto_res_query_txt(const char *name, unsigned char *answer, int answer_length, int *herror) {
  int length = res_query(name, ns_c_in, ns_t_txt, answer, answer_length);
  if (length < 0) {
    *herror = h_errno;
  }
  return length;
}
