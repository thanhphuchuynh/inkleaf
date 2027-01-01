ZIG ?= zig
CXXFLAGS = -std=c++17 -Wall -Wextra -O2
APP = package/inkleaf

.PHONY: test test-arm arm sim archive
build:
	mkdir -p build
build/shelf.so: shelf.cpp $(APP)/shelf.h | build
	$(CXX) $(CXXFLAGS) -dynamiclib shelf.cpp -o $@
build/index: index.cpp | build
	$(CXX) $(CXXFLAGS) $< -o $@
build/home: home.cpp kindle.h warm.h shelf.cpp $(APP)/shelf.h third_party/stb_truetype.h | build
	$(CXX) $(CXXFLAGS) home.cpp shelf.cpp -o $@
test: build/shelf.so build/index build/home
	cp $(APP)/shelf.h build
	KO_HOME=build luajit test.lua
	sh -n $(APP)/start.sh
	python3 test_index.py
	python3 test_home.py
test-arm: build/shelf.so
	python3 test_arm.py
	python3 test_home.py python3 arm_run.py $(APP)/home
arm:
	$(ZIG) cc -x c++ -nostdlib++ -target arm-linux-musleabihf -static -Os -s index.cpp -o $(APP)/index
	$(ZIG) c++ -target arm-linux-gnueabihf -shared -fPIC -fno-exceptions -fno-rtti -nostdlib -Os -Wl,-z,defs shelf.cpp -o $(APP)/shelf.so
	$(ZIG) c++ -target arm-linux-musleabihf -mcpu=cortex_a7 -static -Os -s -fno-exceptions -fno-rtti home.cpp shelf.cpp -o $(APP)/home
build/InkLeaf: simulator.mm shelf.cpp $(APP)/shelf.h | build
	$(CXX) $(CXXFLAGS) -fobjc-arc -framework Cocoa simulator.mm shelf.cpp -o $@
sim: build/InkLeaf
	build/InkLeaf
archive: test
	rm -f build/InkLeaf-Basic4.zip
	cd package && zip -q ../build/InkLeaf-Basic4.zip extensions/inkleaf/config.xml extensions/inkleaf/menu.json \
		inkleaf/index inkleaf/home inkleaf/shelf.h inkleaf/shelf.so inkleaf/start.sh inkleaf/patches/1-inkleaf-home.lua \
		inkleaf/patches/2-inkleaf.lua inkleaf/patches/8-inkleaf-state.lua
