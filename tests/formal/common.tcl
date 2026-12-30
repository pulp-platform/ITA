# Copyright 2026 ITA contributors.
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0
#
# Helpers shared by the FormalRNM suites. A suite states the verdict that it expects for every
# property. A wrong verdict does not stop the suite; finish_suite reports all of them and fails.

set ::here   [file dirname [file normalize [info script]]]
set ::rtl    [file normalize $::here/../../src]
set ::deps   [expr {[info exists ::env(ITA_FORMAL_DEPS)] ? $::env(ITA_FORMAL_DEPS) : "$::here/deps"}]
set ::checks $::here/checks
set ::models $::here/models
set ::cc     $::deps/common_cells/src
set ::tc     $::deps/tech_cells_generic/src
set ::hwpe   $::deps/hwpe-stream/rtl
set ::scm    $::deps/scm/latch_scm

# A small array for the proofs about control. Two heads only make counter_t wide enough for
# count_soft_q[5:0] in ita_softmax.sv.
set ::small {ITA_N=4 ITA_M=4 ITA_S=4 ITA_P=4 ITA_E=4 ITA_H=2}

set ::wrong {}
set ::total 0
set ::copies {}

# Elaborates `top` from `files`. Options: -defines {A=1 B}, -params {P=1}, -multiclock 1
proc design {top files args} {
    array set opt {-defines {} -params {} -multiclock 0}
    array set opt $args
    reset
    set_jobs 1
    set_multiclock $opt(-multiclock)
    set cmd [list read_sv]
    foreach d $opt(-defines) { lappend cmd -define $d }
    eval $cmd [list $::cc/cf_math_pkg.sv $::rtl/ita_package.sv] $files
    set cmd [list elaborate -top $top]
    foreach p $opt(-params) { lappend cmd -param $p }
    eval $cmd
    set ::design $top
    foreach o {-defines -params} { if {$opt($o) ne {}} { append ::design " \[$opt($o)\]" } }
    puts "\n=== $::design ==="
}

# A copy of `file` without the lines between "pragma translate_off" and "pragma translate_on",
# which synthesis ignores as well. Line numbers stay the same.
proc synthesized {file} {
    set in [open $file r]; set lines [split [read $in] \n]; close $in
    set dir [expr {[info exists ::env(TMPDIR)] ? $::env(TMPDIR) : "/tmp"}]/ita_formal_[pid]
    file mkdir $dir
    set path $dir/[file tail $file]
    set out [open $path w]
    set off 0
    foreach line $lines {
        if {[string match "*pragma translate_off*" $line]} { set off 1 }
        puts $out [expr {$off ? "" : $line}]
        if {[string match "*pragma translate_on*" $line]} { set off 0 }
    }
    close $out
    lappend ::copies $path
    return $path
}

# A copy of `file` with one piece of code replaced, to see whether the properties notice it.
proc mutated {file from to} {
    set in [open $file r]; set text [read $in]; close $in
    set at [string first $from $text]
    if {$at < 0} { error "'$from' is not in $file" }
    set dir [expr {[info exists ::env(TMPDIR)] ? $::env(TMPDIR) : "/tmp"}]/ita_formal_[pid]
    file mkdir $dir
    set path $dir/mutated_[file tail $file]
    set out [open $path w]
    puts -nonewline $out [string replace $text $at [expr {$at + [string length $from] - 1}] $to]
    close $out
    lappend ::copies $path
    return $path
}

# The same property for several indices: `each 3 {lane[#].a}` is lane[0].a lane[1].a lane[2].a
proc each {n args} {
    set props {}
    foreach p $args { for {set i 0} {$i < $n} {incr i} { lappend props [string map [list # $i] $p] } }
    return $props
}

# `reach` is a depth within which the trigger of an implication must occur, or 0 for no such check.
proc verdict {expected props depth engine timeout reach} {
    foreach p $props {
        incr ::total
        set start [clock milliseconds]
        if {[catch {prove -engine $engine -depth $depth -property $p -timeout $timeout -no_vacuity} got]} {
            set got "ERROR: $got"
        }
        if {$reach && $got in {PASS PROVEN}} {
            if {[check_vacuity -depth $reach -property $p] ne "OK"} { append got " but VACUOUS" }
            clear_property
            set_depth $depth
        }
        set secs [format %.1f [expr {([clock milliseconds] - $start) / 1000.0}]]
        set ok [expr {$got in $expected}]
        puts "RESULT [expr {$ok ? "ok" : "MISMATCH"}] $::design: $p is $got, expected [join $expected { or }] (depth $depth, ${secs}s)"
        if {!$ok} { lappend ::wrong "$::design: $p is $got, expected [join $expected { or }]" }
        flush stdout
    }
}

# Holds in every cycle, without a bound (k-induction).
proc proven {props {depth 4} {reach 8} {timeout 300000}} { verdict PROVEN $props $depth kinduction $timeout $reach }
# Holds in the first `depth` cycles.
proc bounded {props depth {timeout 1200000}} { verdict {PASS PROVEN} $props $depth bmc $timeout $depth }
# A known weakness of the design or of its use.
proc must_fail {props depth {timeout 600000}} { verdict FAIL $props $depth bmc $timeout 0 }
# The scenario can happen.
proc covered {props depth {timeout 600000}} { verdict COVERED $props $depth bmc $timeout 0 }

proc finish_suite {} {
    foreach path $::copies { file delete $path; catch { file delete [file dirname $path] } }
    puts "\nSUITE [expr {$::total - [llength $::wrong]}] of $::total verdicts as expected"
    foreach w $::wrong { puts "  $w" }
    if {[llength $::wrong]} { error "[llength $::wrong] unexpected verdicts" }
    reset
}
