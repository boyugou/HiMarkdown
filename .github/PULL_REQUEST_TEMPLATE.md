## What and why

<!-- One or two sentences: what changes, and the problem it solves. -->

## Checklist

See `CONTRIBUTING.md`'s full Pull Request Checklist for details. At minimum:

- [ ] `swift test` passes.
- [ ] New behavior has a focused test; for a bug fix, the test failed before the fix.
- [ ] `./script/build_and_run.sh --verify` passes if app/packaging/launch behavior changed.
- [ ] Long-document benchmarks were run if parser, renderer, scheduling, search, input, delete, load, or save paths could be affected.
- [ ] Docs updated if architecture, build, packaging, or contribution expectations changed.
- [ ] No new hotspot-file growth without splitting into a colocated file (see `CONTRIBUTING.md`'s Hotspot Policy).
