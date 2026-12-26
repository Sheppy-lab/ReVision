"""Who keeps the Mac busy? Counts the threads that want a core, by program, and adds up what each program gets."""
import collections
import re
import subprocess
import sys

names, waiting, cpu, count = {}, collections.Counter(), collections.Counter(), collections.Counter()
for line in subprocess.run(["ps", "-Aceo", "pid,pcpu,comm"], capture_output=True, text=True).stdout.splitlines()[1:]:
    pid, used, name = line.split(None, 2)
    names[pid] = name
    cpu[name] += float(used)
    count[name] += 1
# The first line of a process starts with its user, and those of its other threads with its number.
for line in subprocess.run(["ps", "-AM"], capture_output=True, text=True).stdout.splitlines()[1:]:
    match = re.match(r"\S*\s+(\d+)\s+(?:\S+\s+)?(\d+\.\d)\s+([A-Z]\S*)\s", line)
    if match and match[3][0] in "RU":
        waiting[names.get(match[1], "?"), match[3][0]] += 1
print("=== threads that want a core or are held up:", sum(waiting.values()))
print(", ".join(f"{name} {state}{number}" for (name, state), number in waiting.most_common(int(sys.argv[1]) if len(sys.argv) > 1 else 40)))
print("=== share of the cores:", round(sum(cpu.values())), "%")
print(", ".join(f"{name} {used:.0f}%" + (f" ({count[name]}x)" if count[name] > 1 else "") for name, used in cpu.most_common(30)))
