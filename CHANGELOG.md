# Changelog

## [1.2.2](https://github.com/suree33/gh-pr-todo-action/compare/v1.2.1...v1.2.2) (2026-12-30)


### Miscellaneous Chores

* **deps:** bump bash from `2556c2d` to `cf0cad9` in /tests/bash-3.2 ([#25](https://github.com/suree33/gh-pr-todo-action/issues/25)) ([7215b02](https://github.com/suree33/gh-pr-todo-action/commit/7215b02de5b310dd9118c0c84699d24b86e520b2))
* **deps:** bump taiki-e/install-action from 2.90.11 to 2.90.13 in the workflows group ([#22](https://github.com/suree33/gh-pr-todo-action/issues/22)) ([0ccd34b](https://github.com/suree33/gh-pr-todo-action/commit/0ccd34b1f722da5a142f016f6ef3310014ef3738))
* **deps:** bump the workflows group with 2 updates ([#24](https://github.com/suree33/gh-pr-todo-action/issues/24)) ([ef7943d](https://github.com/suree33/gh-pr-todo-action/commit/ef7943d9441ebdc5a5de7ee95ed2395641ed87bd))
* **deps:** bump the workflows group with 2 updates ([#26](https://github.com/suree33/gh-pr-todo-action/issues/26)) ([9a53c97](https://github.com/suree33/gh-pr-todo-action/commit/9a53c97039039607fd29f824ade0b0b08b89f3f6))

## [1.2.1](https://github.com/suree33/gh-pr-todo-action/compare/v1.2.0...v1.2.1) (2026-12-04)


### Bug Fixes

* count prerelease CLI releases from a single scan ([fc4c03f](https://github.com/suree33/gh-pr-todo-action/commit/fc4c03fff75ba577f7534a9c74dac9af7c7efe68))
* count TODOs without trusting numeric output lines ([fc4c03f](https://github.com/suree33/gh-pr-todo-action/commit/fc4c03fff75ba577f7534a9c74dac9af7c7efe68))
* **deps:** bump actions/cache from 5.1.0 to 6.1.0 ([#21](https://github.com/suree33/gh-pr-todo-action/issues/21)) ([d6ea4f2](https://github.com/suree33/gh-pr-todo-action/commit/d6ea4f21f0bfbe476bfe5a80e78bee529a9d71d7))
* **deps:** pin actions/cache to a commit SHA ([#13](https://github.com/suree33/gh-pr-todo-action/issues/13)) ([8dc96a4](https://github.com/suree33/gh-pr-todo-action/commit/8dc96a40f9d5e6b2728aefc362d03fcb1c697d4b))
* honor truthy cache values such as yes ([fc4c03f](https://github.com/suree33/gh-pr-todo-action/commit/fc4c03fff75ba577f7534a9c74dac9af7c7efe68))
* keep every line of a multi-line extra-args ([fc4c03f](https://github.com/suree33/gh-pr-todo-action/commit/fc4c03fff75ba577f7534a9c74dac9af7c7efe68))
* read todo-count from compact or reordered JSON ([fc4c03f](https://github.com/suree33/gh-pr-todo-action/commit/fc4c03fff75ba577f7534a9c74dac9af7c7efe68))
* reject exact versions that are not SemVer tags ([fc4c03f](https://github.com/suree33/gh-pr-todo-action/commit/fc4c03fff75ba577f7534a9c74dac9af7c7efe68))
* run correctly on macOS bash 3.2 when extra-args is blank ([fc4c03f](https://github.com/suree33/gh-pr-todo-action/commit/fc4c03fff75ba577f7534a9c74dac9af7c7efe68))


### Refactoring

* rebuild tests, CI and release workflows ([#14](https://github.com/suree33/gh-pr-todo-action/issues/14)) ([57e004b](https://github.com/suree33/gh-pr-todo-action/commit/57e004bc1025ff53cde64bca015b8357ad2ef9ae))


### Miscellaneous Chores

* **deps:** bump taiki-e/install-action from 2.90.10 to 2.90.11 in the workflows group across 1 directory ([#18](https://github.com/suree33/gh-pr-todo-action/issues/18)) ([3fad321](https://github.com/suree33/gh-pr-todo-action/commit/3fad321732c2dd3ce90ef9df73c6ffd064261bed))
* keep the bash 3.2 test image on bash 3.2 ([#20](https://github.com/suree33/gh-pr-todo-action/issues/20)) ([bd6c17c](https://github.com/suree33/gh-pr-todo-action/commit/bd6c17c8661412ed4eaa6d8c8cf2218abfd9c473))

## [1.2.0](https://github.com/suree33/gh-pr-todo-action/compare/v1.1.0...v1.2.0) (2026-12-03)


### Features

* accept major and minor version ranges ([#11](https://github.com/suree33/gh-pr-todo-action/issues/11)) ([c389919](https://github.com/suree33/gh-pr-todo-action/commit/c38991991d05cbf61d360c223ff67c40bc9e8b9e))


### Miscellaneous Chores

* limit smoke tests to Ubuntu ([#7](https://github.com/suree33/gh-pr-todo-action/issues/7)) ([357cd89](https://github.com/suree33/gh-pr-todo-action/commit/357cd893ba86d7eecdbea528a62c5cad1b748cf3))
* move the minor tag alongside the major tag on release ([#10](https://github.com/suree33/gh-pr-todo-action/issues/10)) ([102ce25](https://github.com/suree33/gh-pr-todo-action/commit/102ce25d946fdf92c5d1c03072a155a7d170b20d))

## [1.1.0](https://github.com/suree33/gh-pr-todo-action/compare/v1.0.0...v1.1.0) (2026-12-03)


### Performance Improvements

* scan once using gh-pr-todo JSON output ([#2](https://github.com/suree33/gh-pr-todo-action/issues/2)) ([2a937b3](https://github.com/suree33/gh-pr-todo-action/commit/2a937b3d25fdd42e481faa84a9036e90d2508b7b))


### Miscellaneous Chores

* add release-please and move the major tag on release ([#5](https://github.com/suree33/gh-pr-todo-action/issues/5)) ([51d03ac](https://github.com/suree33/gh-pr-todo-action/commit/51d03acea18ed03b40f74a1fe9df82601aff5156))
* test against latest gh-pr-todo release ([1ab7640](https://github.com/suree33/gh-pr-todo-action/commit/1ab764056353a305394bdafaf8e424a870a8a18a))
