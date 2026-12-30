// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// The integer model of GELU in PyITA (PyITA/gelu.py).
package fv_gelu_pkg;
  import ita_package::*;
  // i_gelu() of PyITA, without its clipping of -128 to -127.
  function automatic int gelu(requant_t q, gelu_const_t b, gelu_const_t c);
    int abs_q, clipped, d, l;
    abs_q   = q < 0 ? -int'(q) : int'(q);
    clipped = abs_q > -int'(b) ? -int'(b) : abs_q;
    d       = clipped + int'(b);
    l       = d * d + int'(c);
    return int'(q) * ((q < 0 ? -l : l) + int'(c));
  endfunction
  // get_i_gelu_constants() rounds b = -1.769/S and c = -1/(0.2888*S*S). If c fits in 16 bits, then
  // b is at least -172.
  function automatic logic constants_ok(gelu_const_t b, gelu_const_t c);
    return b >= -172 && b <= 0 && c <= 0;
  endfunction
endpackage
