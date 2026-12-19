## What and why

<!-- One or two sentences: what changes, and the problem it solves. -->

## Checklist

See the [contribution guide](https://github.com/boyugou/HiMarkdown/blob/main/CONTRIBUTING.md) for the verification workflow.

- [ ] Static checks and the test suite pass.
- [ ] New behavior has a focused test; for a bug fix, the test failed before the fix.
- [ ] `./script/build_and_run.sh --verify` passes if app/packaging/launch behavior changed.
- [ ] Long-document benchmarks were run if parser, renderer, scheduling, search, input, delete, load, or save paths could be affected.
- [ ] Docs updated if architecture, build, packaging, or contribution expectations changed.
- [ ] New logic has a clear owner and responsibilities remain focused.
