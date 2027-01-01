#!/bin/sh
# Compile and execute the generated machines, including the case from issue #30.
set -eu
compiler="$PWD/fsmlc"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

cat >nested.fsm <<'EOF'
fsm nested {
    state [reset] S01 on (1) go S02;
    until(2) {
        until(10) {
            state S02 on (1) go S03;
            state S03 on (1) retry;
        } err INNER;
    } err OUTER;
    state [err] FAILED;
}
EOF

cat >later.fsm <<'EOF'
fsm later {
    until(2) {
        until(3) {
            state [reset] FIRST on (1) retry;
        } go NEXT;
        state NEXT on (1) retry;
    } err OUTER;
    state [err] FAILED;
}
EOF

for machine in nested later; do
	if ! "$compiler" "$machine.fsm"; then
		echo "Could not compile $machine.fsm" >&2
		exit 1
	fi
done
grep -q 'NEXT -> FIRST ' fsm.dot

cat >check.c <<'EOF'
#include <assert.h>
#include "nested_fsm.h"
#include "later_fsm.h"

int main(void)
{
    nested_fsm->reset();
    assert(nested_fsm->exec() == nestedState__S02);
    for (int i = 0; i < 10; ++i) {
        assert(nested_fsm->exec() == nestedState__S03);
        assert(nested_fsm->exec() == nestedState__S02);
    }
    assert(nested_fsm->exec() == nestedState__FAILED);
    assert(nested_fsm->err() == nestedErr__INNER);

    later_fsm->reset();
    for (int outer = 0; outer < 2; ++outer) {
        for (int inner = 0; inner < 3; ++inner)
            assert(later_fsm->exec() == laterState__FIRST);
        assert(later_fsm->exec() == laterState__NEXT);
        assert(later_fsm->exec() == laterState__FIRST);
    }
    assert(later_fsm->exec() == laterState__FAILED);
    assert(later_fsm->err() == laterErr__OUTER);
    return 0;
}
EOF
"${CC:-cc}" -std=c99 check.c nested_fsm.c later_fsm.c -o check
./check
echo "Nested until tests passed"
