"""Synthesize the original mono vehicle loops and combat sounds used in Phase 4."""

import math
import random
import struct
import wave
from pathlib import Path

RATE = 22_050
OUT = Path(__file__).resolve().parents[1] / "assets" / "audio"
TAU = math.tau


def wav(name, duration, sound):
    random_source = random.Random(9381)
    samples = []
    for index in range(round(duration * RATE)):
        sample = sound(index / RATE, random_source.uniform(-1.0, 1.0))
        samples.append(round(max(-1.0, min(1.0, sample)) * 32_767))
    with wave.open(str(OUT / (name + ".wav")), "wb") as file:
        file.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        file.writeframes(struct.pack("<" + "h" * len(samples), *samples))


def hum(time, base):
    phase = TAU * base * time
    return .41 * math.sin(phase) + .16 * math.sin(phase * 2) + .11 * math.sin(phase * 4)


def rotor(time, _noise):
    phase = TAU * 12 * time
    pulse = (.5 + .5 * math.cos(phase)) ** 6
    return .34 * pulse * math.sin(TAU * 63 * time) + .14 * math.sin(phase) + .09 * math.sin(TAU * 113 * time)


def transient(time, noise, pitch, decay, grit):
    sweep = TAU * pitch * (time + .014 * (1 - math.exp(-44 * time)))
    tail = grit * noise * math.exp(-time * decay * 1.85) + .39 * math.sin(sweep) * math.exp(-time * decay)
    return tail * min(1, time * 1000)


def main():
    wav("coupe_engine", 1.0, lambda t, _n: hum(t, 77) * (.86 + .14 * math.sin(TAU * 7 * t)))
    wav("tank_engine", 1.0, lambda t, _n: hum(t, 48) * (.75 + .25 * math.sin(TAU * 12 * t)) + .08 * math.sin(TAU * 151 * t))
    wav("helicopter_rotor", 1.0, rotor)
    wav("vehicle_gun", .24, lambda t, n: transient(t, n, 155, 34, .61))
    wav("vehicle_cannon", .58, lambda t, n: transient(t, n, 63, 10, .76))
    wav("vehicle_rocket", .38, lambda t, n: transient(t, n, 111, 13, .56))
    wav("vehicle_blast", .68, lambda t, n: transient(t, n, 43, 7, .52))


if __name__ == "__main__":
    main()
