"""Print the fish resume-job script that is embedded in a Rex binary."""

import sys

START = b"builtin set -l rex_argv (builtin string split0 <$argv[1]/argv)\n"
END = b"  rex_job_after\nend\n"

with open(sys.argv[1], "rb") as binary_file:
    binary = binary_file.read()

start_count = binary.count(START)
if start_count != 1:
    sys.exit(f"{sys.argv[1]}: found the start of the fish resume job {start_count} times, expected once")

start = binary.index(START)
end = binary.find(END, start)
if end == -1:
    sys.exit(f"{sys.argv[1]}: found no end of the fish resume job after its start")

sys.stdout.buffer.write(binary[start : end + len(END)])
