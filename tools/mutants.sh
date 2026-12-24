#!/bin/bash
# Copyright 2026 The jaws contributors
# SPDX-License-Identifier: Apache-2.0

# Shows that jaws's tests find defects: breaks one thing in each of many copies of the can, and checks that the test
# named for it fails. The copies are packages of one build, which runs JOBS actions at a time (default 4).
#
#   tools/mutants.sh WORK [NAME...]
#
# WORK, which must not exist, gets the copies and the logs. NAMEs run only those mutants. The tests run with proofs off,
# since few contracts speak of a result and the proofs would accept most of these defects.

set -euo pipefail
root=$(dirname "$(dirname "$(realpath "$0")")")
[ $# -ge 1 ] || { echo "usage: $0 WORK [NAME...]" >&2; exit 2; }
[ ! -e "$1" ] || { echo "error: $1 exists" >&2; exit 1; }
mkdir -p "$1"
work=$(realpath "$1")
shift
only=" $* "
names=()
tests=()

# copy NAME: a package with the can's code, whose proofs are off.
copy() {
  mkdir "$work/$1"
  cp -r "$root/src" "$root/specs" "$root/proofs" "$work/$1/"
  sed -E 's/^(rattle_library|rattle_test)\($/&\n    proved = False,/' "$root/BUILD.bazel" > "$work/$1/BUILD.bazel"
}

# mutant NAME TEST FILE OLD NEW: OLD must be in FILE exactly once.
mutant() {
  local name=$1 test=$2 file=$3 old=$4 new=$5 source rest
  source=$(cat "$root/src/$file"; echo .)
  source=${source%.}
  rest=${source#*"$old"}
  [ "$rest" != "$source" ] || { echo "error: $name: $file has no such text" >&2; exit 1; }
  [ "${rest#*"$old"}" = "$rest" ] || { echo "error: $name: $file has that text more than once" >&2; exit 1; }
  grep -F "fn $test()" "$root/src/tests.rt" > /dev/null || { echo "error: $name: there is no test $test" >&2; exit 1; }
  [ "$only" = "  " ] || [[ $only == *" $name "* ]] || return 0
  names+=("$name")
  tests+=("$test")
  copy "$name"
  printf '%s' "${source/"$old"/"$new"}" > "$work/$name/src/$file"
}

cp "$root/MODULE.bazel" "$work/"
copy unbroken

# Reading.
mutant depth-off-by-one nesting_has_a_limit parse.rt 'nested.len() >= options.max_depth' 'nested.len() > options.max_depth'
mutant values-off-by-one values_have_a_limit_if_asked parse.rt 'values >= options.max_values' 'values > options.max_values'
mutant whitespace a_wrong_byte_is_named_by_its_offset parse.rt "bytes[at] == b'\\n' ||" "bytes[at] == 0x0b || bytes[at] == b'\\n' ||"
mutant wrong-bracket a_wrong_byte_is_named_by_its_offset parse.rt "if in_object { b'}' } else { b']' }" "if byte == b'}' { b'}' } else { b']' }"
mutant trailing-comma-array a_wrong_byte_is_named_by_its_offset parse.rt \
  'if in_object { Expect::Name } else { Expect::Value }' 'if in_object { Expect::Name } else { Expect::ValueOrEnd }'
mutant trailing-comma-object a_wrong_byte_is_named_by_its_offset parse.rt \
  'if in_object { Expect::Name } else { Expect::Value }' 'if in_object { Expect::NameOrEnd } else { Expect::Value }'
mutant trailing-data a_text_has_one_whole_value parse.rt 'JsonErrorKind::TrailingData, at' 'JsonErrorKind::UnexpectedByte, at'
mutant unfinished a_text_has_one_whole_value parse.rt 'expect != Expect::AfterValue || nested.len() > 0' 'expect != Expect::AfterValue'
mutant literal a_wrong_byte_is_named_by_its_offset parse.rt 'bytes[from + i] != rest[i]' 'false'
mutant leading-zero wrong_numbers parse.rt 'at - start > 1 &&' 'at - start > 9 &&'
mutant no-digits wrong_numbers parse.rt 'if end > from {' 'if end >= from {'
mutant control-character wrong_strings parse.rt 'byte < 0x20' 'byte < 0x10'
mutant escape-n strings_lose_their_escapes parse.rt "b'n' => '\\n'," "b'n' => 'n',"
mutant escape-length strings_lose_their_escapes parse.rt 'Ok((character, at + 2))' 'Ok((character, at + 1))'
mutant hex-uppercase strings_lose_their_escapes parse.rt "byte - b'A' + 10" "byte - b'A' + 11"
mutant pair-value the_ends_of_the_surrogates parse.rt '(low - 0xdc00)' '(low - 0xdbff)'
mutant pair-second-half wrong_strings parse.rt 'low >= 0xdc00 && low < 0xe000' 'low >= 0xdc00 && low < 0xf000'
mutant pair-start strings_lose_their_escapes parse.rt 'at + 12' 'at + 11'
mutant repeated-kept names_do_not_repeat parse.rt '&& !allows_repeated_names' '&& allows_repeated_names'
mutant repeated-first names_do_not_repeat parse.rt 'if earlier < at' 'if earlier > at'
mutant repeated-order names_do_not_repeat parse.rt 'a.text.cmp(b.text).then(a.at.cmp(&b.at))' 'a.at.cmp(&b.at)'
mutant utf8-offset wrong_strings parse.rt 'error.valid_up_to()' '0'
mutant decoded-start strings_lose_their_escapes parse.rt 'let low = document.decoded.len();' 'let low = 0;'

# Values.
mutant last-member names_may_repeat_if_allowed value.rt 'if its_name == name {' 'if found.is_none() && its_name == name {'
mutant after-container members_keep_their_order_and_names_their_escapes_text value.rt \
  'Shape::Array | Shape::Object => Some(node.high),' 'Shape::Array => Some(node.high),'
mutant infinite numbers_are_doubles_and_text value.rt 'if value.is_finite() { Some(value) } else { None }' 'Some(value)'
mutant text-of-array a_value_has_the_text_it_was_written_with parse.rt 'Node { end, high: after, ..node }' 'Node { high: after, ..node }'
mutant bool-swapped a_value_is_given_only_as_what_it_is value.rt 'Shape::True => Some(true)' 'Shape::True => Some(false)'

# Writing.
mutant quote-control quoted_text write.rt 'if byte < 0x10 {' 'if byte < 0x0f {'
mutant quote-digit quoted_text write.rt "b'a' + (digit - 10)" "b'A' + (digit - 10)"
mutant quote-backslash quoted_text_reads_back write.rt "|| byte == b'\\\\' {" "{"
mutant comma a_writer_writes_on_one_line write.rt 'Open { is_empty: false, ..open }' 'Open { is_empty: true, ..open }'
mutant indent a_writer_indents write.rt '": "' '":"'
mutant empty-on-one-line a_writer_indents write.rt $'if !open.is_empty {\n                self.line();' $'if true {\n                self.line();'
mutant misuse-two-values misuse_is_reported_at_the_end write.rt 'None => !self.is_begun,' 'None => true,'
mutant misuse-no-name misuse_is_reported_at_the_end write.rt '!open.is_object || self.has_name' 'true'
mutant misuse-wrong-end misuse_is_reported_at_the_end write.rt 'open.is_object == is_object && !self.has_name' '!self.has_name'
mutant misuse-unfinished misuse_is_reported_at_the_end write.rt '!self.is_begun || self.open.len() > 0' '!self.is_begun'
mutant misuse-infinite misuse_is_reported_at_the_end write.rt 'if value.is_finite() {' 'if !value.is_nan() {'

[ ${#names[@]} -gt 0 ] || { echo "error: no mutant has such a name" >&2; exit 1; }
status=0
(cd "$work" && "$root/tools/bazel.sh" test --keep_going --jobs="${JOBS:-4}" --test_output=errors //...) > "$work/build.log" 2>&1 || status=$?
(cd "$work" && "$root/tools/bazel.sh" shutdown)
log_of() { echo "$work/bazel-testlogs/$1/jaws_test/test.log"; }

# Without a defect every test has to pass, or a failure would say nothing. Bazel's status is 3 when only tests fail.
[ "$status" = 3 ] || { echo "error: the build ended with $status and not with failed tests: see $work/build.log" >&2; exit 1; }
grep -E '^//unbroken:jaws_test .*PASSED' "$work/build.log" > /dev/null ||
  { echo "error: the tests do not pass on the code as it is: see $work/build.log" >&2; exit 1; }

missed=0
for i in "${!names[@]}"; do
  name=${names[i]}
  test=${tests[i]}
  if grep -E "$test.*(FAILED|failed)|(FAILED|failed).*$test" "$(log_of "$name")" > /dev/null; then
    echo "found   $name: the test $test fails"
  else
    echo "MISSED  $name: the test $test does not fail: see $(log_of "$name")"
    missed=1
  fi
done
[ $missed = 0 ] || exit 1
echo "every defect was found: ${#names[@]}"
