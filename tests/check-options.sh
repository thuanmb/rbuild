#!/bin/bash
set -eu

root=$(cd "$(dirname "$0")/.." && pwd -P)
real_make=$(command -v make)
tmpdir=$(mktemp -d)
log_name="result ' \$(unexpected).log"
trap 'rm -f "$tmpdir/ssh" "$tmpdir/make" "$tmpdir/config" "$tmpdir/actual" "$tmpdir/expected" "$tmpdir/env-actual" "$tmpdir/env-expected" "$tmpdir/build/test-suite.log" "$tmpdir/build/$log_name" "$tmpdir/build/Makefile" "$tmpdir/build/run_tests.sh" "$tmpdir/error" "$tmpdir/output"; rmdir "$tmpdir/build" "$tmpdir"' EXIT
mkdir "$tmpdir/build"

cat > "$tmpdir/ssh" <<'EOF'
#!/bin/sh
shift 7
exec sh -c "$1"
EOF
cat > "$tmpdir/make" <<'EOF'
#!/bin/sh
if [ "${RUN_REAL_MAKE:-0}" = 1 ]; then
    exec "$REAL_MAKE" "$@"
fi
printf '%s\0' "${RBUILD_TEST_PATTERN+x}" "${RBUILD_TEST_PATTERN-}" \
    "$RBUILD_SKIP_TEST_DATA_INIT" "$@" > "$CAPTURE"
printf '%s\0' "${TEST_LOGLEVEL+x}" "${TEST_LOGLEVEL-}" \
    "${PORT_NUMBER_OFFSET+x}" "${PORT_NUMBER_OFFSET-}" > "$ENV_CAPTURE"
exit "${TEST_MAKE_STATUS:-0}"
EOF
chmod +x "$tmpdir/ssh" "$tmpdir/make"
printf 'BUILD_HOST=example\nLOCAL_DIR=%s\nBUILD_DIR=%s\n' \
    "$root" "$tmpdir/build" > "$tmpdir/config"
unset TEST_LOGLEVEL PORT_NUMBER_OFFSET
export PATH="$tmpdir:$PATH" CAPTURE="$tmpdir/actual" ENV_CAPTURE="$tmpdir/env-actual" REAL_MAKE="$real_make"
printf 'suite output\n' > "$tmpdir/build/test-suite.log"

assert_result() {
    if ! cmp -s "$tmpdir/expected" "$tmpdir/actual"; then
        echo "Unexpected make environment or arguments" >&2
        exit 1
    fi
}

RBUILD_TEST_PATTERN=old RBUILD_SKIP_TEST_DATA_INIT=1 \
    "$root/rbuild" -i "$tmpdir/config" -t > "$tmpdir/output"
grep -q 'suite output' "$tmpdir/output"
printf '%s\0' '' '' 0 -C "$tmpdir/build" check > "$tmpdir/expected"
assert_result

printf '%s\0' '' '' '' '' > "$tmpdir/env-expected"
cmp "$tmpdir/env-expected" "$tmpdir/env-actual"

level=$'DEBUG \047 $(unexpected)\nnext'
"$root/rbuild" -i "$tmpdir/config" -t -l "$level" -O 700 > "$tmpdir/output"
printf '%s\0' x "$level" x 700 > "$tmpdir/env-expected"
cmp "$tmpdir/env-expected" "$tmpdir/env-actual"

"$root/rbuild" -i "$tmpdir/config" -t -l '' > "$tmpdir/output"
printf '%s\0' x '' '' '' > "$tmpdir/env-expected"
cmp "$tmpdir/env-expected" "$tmpdir/env-actual"

cat > "$tmpdir/build/Makefile" <<'EOF'
check:
	@./run_tests.sh
EOF
cat > "$tmpdir/build/run_tests.sh" <<'EOF'
#!/bin/sh
printf '%s\0' "${TEST_LOGLEVEL+x}" "${TEST_LOGLEVEL-}" \
    "${PORT_NUMBER_OFFSET+x}" "${PORT_NUMBER_OFFSET-}" > "$ENV_CAPTURE"
EOF
chmod +x "$tmpdir/build/run_tests.sh"
RUN_REAL_MAKE=1 "$root/rbuild" -i "$tmpdir/config" -t -l "$level" -O 700 > "$tmpdir/output"
printf '%s\0' x "$level" x 700 > "$tmpdir/env-expected"
cmp "$tmpdir/env-expected" "$tmpdir/env-actual"

"$root/rbuild" -i "$tmpdir/config" -tN
printf '%s\0' '' '' 1 -C "$tmpdir/build" check > "$tmpdir/expected"
assert_result

pattern=$'test * \047 $(unexpected)\nnext'
"$root/rbuild" -i "$tmpdir/config" -tNP "$pattern"
printf '%s\0' x "$pattern" 1 -C "$tmpdir/build" check > "$tmpdir/expected"
assert_result

"$root/rbuild" -i "$tmpdir/config" -t -P ''
printf '%s\0' x '' 0 -C "$tmpdir/build" check > "$tmpdir/expected"
assert_result

printf 'test failure\n' > "$tmpdir/build/test-suite.log"
if TEST_MAKE_STATUS=7 "$root/rbuild" -i "$tmpdir/config" -t > "$tmpdir/output" 2> "$tmpdir/error"; then
    echo "Expected make check failure" >&2
    exit 1
else
    status=$?
fi
[ "$status" -eq 1 ]
grep -q 'test failure' "$tmpdir/output"

printf 'complete test output\n' > "$tmpdir/build/$log_name"
"$root/rbuild" -i "$tmpdir/config" -t -L "$log_name" > "$tmpdir/output"
grep -q 'complete test output' "$tmpdir/output"

if TEST_MAKE_STATUS=7 "$root/rbuild" -i "$tmpdir/config" -t \
    -L "$tmpdir/build/$log_name" > "$tmpdir/output" 2> "$tmpdir/error"; then
    echo "Expected make check failure with requested log" >&2
    exit 1
fi
grep -q 'complete test output' "$tmpdir/output"
if grep -q 'test failure' "$tmpdir/output"; then
    echo "Default log printed instead of requested log" >&2
    exit 1
fi

if "$root/rbuild" -i "$tmpdir/config" -t -L missing.log 2> "$tmpdir/error"; then
    echo "Expected missing log failure" >&2
    exit 1
fi
grep -q 'missing.log' "$tmpdir/error"

echo "check option tests passed"
