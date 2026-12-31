# 开发用快捷入口；正式产物请用 package/build-deb.sh（会额外拼数据目录、打 deb）。
#
# 先编译好自带 librime（package/build-librime.sh 会装到 /opt/keke-deps），再：
#   make            # 编译引擎，默认装着 /usr 和 /usr/share/keke-wubi/rime-data
#   make install    # 装到系统（开发机器上用，别在用户机器上这么干）
#   make deb        # 出 deb

ifeq (${PREFIX},)
	PREFIX=/usr
endif
sharedir = $(PREFIX)/share

ifeq (${builddir},)
	builddir=build
endif

all: ibus-engine

ibus-engine:
	mkdir -p $(builddir)
	(cd $(builddir); cmake -DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_INSTALL_PREFIX=$(PREFIX) \
		-DCMAKE_INSTALL_DATADIR=$(sharedir) \
		-DRIME_DATA_DIR=$(sharedir)/keke-wubi/rime-data .. && $(MAKE))
	@echo ':)'

install:
	(cd $(builddir); $(MAKE) install)

uninstall:
	(cd $(builddir); xargs rm < install_manifest.txt)

deb:
	./package/build-deb.sh $(builddir)

clean:
	if [ -e $(builddir) ]; then rm -R $(builddir); fi
