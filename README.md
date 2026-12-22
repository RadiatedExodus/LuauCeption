# LuauCeption
Running Luau inside Luau. Inspired by [@Rerumu's LuauInLuau](https://gist.github.com/Rerumu/ecaf1de2f2b31d0fa91b9bac8e1e15d8).

## Build
```
emcmake cmake -DCMAKE_BUILD_TYPE=RelWithDebInfo
cmake --build build --config RelWithDebInfo
ctest --test-dir build --output-on-failure
cmake --install build --config RelWithDebInfo
```

## Special thanks
- [@Rerumu](https://github.com/Rerumu) - a LOT of troubleshooting
- Tryptamine (@Lemonchat) - C exception handling
- gamerer123 (@Lemonchat) - pointing out a oversight in the V3 implementation (that broke number precision)

## Legal
Luau is a trademark of Roblox Corporation.
This project is not affiliated with or endorsed by Roblox or the Luau team.
