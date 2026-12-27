# Conformance

`run.sh` runs jaws on JSONTestSuite's texts and fails if it answers one of them otherwise than below. It needs an
installed Rattle toolchain 0.27.376.

| Files in `test_parsing/` | Texts | jaws |
|---|---|---|
| `y_*.json` | 95 | Accepts them. Two have an object with a repeated name, which it accepts only with `allow_repeated_names` |
| `n_*.json` | 188 | Refuses them |
| `i_*.json` | 35 | RFC 8259 leaves the choice. `CHOICES` in `src/main.rt` has the answer for each, and why |

Each accepted text is also written again by a `Writer`, on one line and indented, and has to read back as the same
values.

The files are the folder `test_parsing` of [JSONTestSuite](https://github.com/nst/JSONTestSuite) at commit
`1ef36fa01286573e846ac449e8683f8833c5b26a` of 2024-11-22, unchanged, with its licence: MIT, copyright 2016 Nicolas Seriot.
`SHA256SUMS` pins each file. None of this folder is part of the can.
