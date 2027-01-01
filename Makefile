ZIG ?= zig
CXXFLAGS = -std=c++17 -Wall -Wextra -O2
APP = package/inkleaf

.PHONY: test test-arm arm archive
build:
	mkdir -p build
build/shelf.so: shelf.cpp shelf.h | build
	$(CXX) $(CXXFLAGS) -dynamiclib shelf.cpp -o $@
build/index: index.cpp | build
	$(CXX) $(CXXFLAGS) $< -o $@
build/home: home.cpp kindle.h learn.h library.h shelf.cpp shelf.h third_party/stb_truetype.h | build
	$(CXX) $(CXXFLAGS) home.cpp shelf.cpp -o $@
test: build/shelf.so build/index build/home
	cp $(APP)/shelf.lua $(APP)/learn.lua $(APP)/library.lua $(APP)/levels.tsv $(APP)/words.tsv $(APP)/senses.txt build
	KO_HOME=build luajit test.lua
	sh -n $(APP)/start.sh
	sh -n package/documents/InkLeaf.sh
	python3 test_index.py
	python3 test_home.py
test-arm:
	python3 test_home.py python3 arm_run.py $(APP)/home
arm:
	$(ZIG) cc -x c++ -nostdlib++ -target arm-linux-musleabihf -static -Os -s index.cpp -o $(APP)/index
	$(ZIG) c++ -target arm-linux-musleabihf -mcpu=cortex_a7 -static -Os -s -fno-exceptions -fno-rtti home.cpp shelf.cpp -o $(APP)/home
archive: test
	rm -f build/InkLeaf-Basic4.zip
	cd package && zip -q ../build/InkLeaf-Basic4.zip extensions/inkleaf/config.xml extensions/inkleaf/menu.json documents/InkLeaf.sh inkleaf/icon.png \
		inkleaf/index inkleaf/home inkleaf/shelf.lua inkleaf/learn.lua inkleaf/library.lua inkleaf/hints.lua inkleaf/lookup.lua inkleaf/page.lua inkleaf/chapter.lua inkleaf/sleep.lua inkleaf/levels.tsv inkleaf/words.tsv inkleaf/senses.txt inkleaf/start.sh inkleaf/patches/1-inkleaf-home.lua \
		inkleaf/patches/2-inkleaf.lua inkleaf/patches/21-inkleaf-wait.lua inkleaf/patches/22-inkleaf-hints.lua inkleaf/patches/8-inkleaf-state.lua
