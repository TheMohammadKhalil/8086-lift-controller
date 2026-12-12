# 8086 Lift Controller

A four-floor lift controller written in 8086 assembly for the 22344 Microprocessors Phase 1 project. The lift serves floors 0–3, sweeps in its current direction before reversing, and records each stop in a trip log.

## Run in emu8086

1. Open [20220408_20220728.asm](20220408_20220728.asm).
2. Click **Emulate**, then **Run**.
3. At the prompt, type up to 16 floor digits and press Enter. At the summary, press **N** for another batch or any other key to print the full log and exit.

From a fresh run, enter `31`. The car stops at floor 1 before floor 3 and logs `A01 DU N001` followed by `A03 DU N002`.

Travel is calculated at 600 ms per floor and door dwell at 1 second for a 5 MHz 8086.
