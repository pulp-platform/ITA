// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// What a module expects of its inputs. It is assumed when the module is checked on its own, and
// asserted when the module is a part of a larger design (FV_INSIDE), which must then keep to it.
`ifndef FV_SVH
`define FV_SVH
`ifdef FV_INSIDE
  `define EXPECT(name, prop) name: assert property (prop);
`else
  `define EXPECT(name, prop) name: assume property (prop);
`endif
`endif
