#!/usr/bin/env bash
# Schema for WING "WLIVE REC" output group (1-based channel indices)

SCHEMA=(
  # 1–10 mono
  "M 1"  "M 2"  "M 3"  "M 4"  "M 5"  "M 6"  "M 7"  "M 8"  "M 9"  "M 10"

  # 11/12 stereo
  "S 11 12"

  # 13–24 mono
  "M 13" "M 14" "M 15" "M 16" "M 17" "M 18"
  "M 19" "M 20" "M 21" "M 22" "M 23" "M 24"

  # 25/26 stereo
  "S 25 26"

  # 27/28 stereo
  "S 27 28"

  # 29–32 mono
  "M 29" "M 30" "M 31" "M 32"

  # BUS stereo pairs
  "S 33 34"
  "S 35 36"
  "S 37 38"
  "S 39 40"
  "S 41 42"

  # 43–46 empty -> omitted

  # 47/48 stereo
  "S 47 48"

  # 49–52 mono
  "M 49" "M 50" "M 51" "M 52"

  # 53–54 empty -> omitted

  # 55/56 stereo
  "S 55 56"

  # 57/58, 59/60, 61/62, 63/64 stereo
  "S 57 58"
  "S 59 60"
  "S 61 62"
  "S 63 64"
)
