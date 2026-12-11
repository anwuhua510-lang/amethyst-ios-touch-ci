# Amethyst iOS 26.4 touch test

This repository builds an unofficial SideStore test IPA from [Amethyst-iOS at commit c1f3aea](https://github.com/AngelAuraMC/Amethyst-iOS/tree/c1f3aeade717cee43309cb58d176246cad69fa32). The workflow checks out that source with its pinned submodules and applies the patches in [.github/amethyst-26.4](.github/amethyst-26.4). The workflow and build scripts record the input versions and source locations for the bundled dependencies.

The source changes are distributed under the same license as Amethyst-iOS. See [LICENSE](LICENSE). The IPA is available under the successful run's **Artifacts** in [Actions](../../actions/workflows/amethyst-26.4-jna.yml). The game itself is downloaded separately by the launcher.