# 全局构建版本与路径参数定义
ARG NGINX_VERSION=1.31.11
ARG NJS_VERSION=1.0.3

# Nginx源码根目录，统一管理所有源码相关文件
ARG NGINX_SRC_DIR=/usr/src/nginx
# Nginx模块存放目录，基于源码根目录关联定义
ARG NGINX_MODULES_DIR=${NGINX_SRC_DIR}/modules

ARG PCRE2_VERSION=10.47
ARG JEMALLOC_VERSION=5.4.0
ARG ZSTD_VERSION=1.6.0
ARG LUAJIT_VERSION=2.1-20250826
ARG VTS_VERSION=0.2.7
ARG CACHE_PURGE=3.0.4

ARG LUAJIT_INC=/usr/local/include/luajit-2.1
ARG LUAJIT_LIB=/usr/local/share/lua/5.1
ARG OPENSSL_VERSION=4.1.1
ARG OPENSSL_SRC_DIR=/usr/src/openssl
ARG NGX_TLS_DYN_SIZE=nginx__dynamic_tls_records_1.31.11+.patch

# 构建阶段：编译Nginx及所有依赖组件与模块
FROM debian:bookworm-slim AS nginx-build
ARG NGINX_VERSION
ARG NJS_VERSION
ARG LUAJIT_VERSION
ARG VTS_VERSION
ARG CACHE_PURGE
ARG LUAJIT_INC
ARG LUAJIT_LIB
ARG OPENSSL_VERSION
ARG OPENSSL_SRC_DIR
ARG PCRE2_VERSION
ARG JEMALLOC_VERSION
ARG ZSTD_VERSION
ARG NGINX_SRC_DIR
ARG NGINX_MODULES_DIR
ARG NGX_TLS_DYN_SIZE

# 配置编译环境变量
ENV PKG_CONFIG_PATH=/usr/local/lib/pkgconfig:/usr/lib/pkgconfig \
    CFLAGS="-fPIC -O2 -DNDEBUG -g -ffunction-sections -fdata-sections -D_FORTIFY_SOURCE=2 -fstack-protector-strong -fstack-clash-protection -Wformat -Werror=format-security -fno-plt" \
    CXXFLAGS="-fPIC -O2 -DNDEBUG -g -ffunction-sections -fdata-sections -D_FORTIFY_SOURCE=2 -fstack-protector-strong -fno-plt" \
    LDFLAGS="-Wl,--as-needed,-O1,--sort-common -Wl,-z,pack-relative-relocs -Wl,-z,relro,-z,now -Wl,--gc-sections"

# 安装编译依赖包，创建工作目录，配置系统库加载路径
RUN set -eux; \
    apt-get update && \
    apt-get install -y --no-install-recommends ca-certificates \
    wget git gcc g++ make patch unzip libtool autoconf \
    libpcre3-dev zlib1g-dev libgeoip-dev libperl-dev \
    libbrotli-dev libzmq3-dev liblua5.1-dev libyaml-dev libxml2-dev \
    libcurl4-openssl-dev libjansson-dev libmagic-dev libtar-dev libmaxminddb-dev \
    libxslt-dev libgd-dev libmail-dkim-perl libjwt-dev \
    libnginx-mod-http-dav-ext libpcre2-dev libjemalloc-dev binutils; \
    mkdir -p ${NGINX_SRC_DIR}/src ${NGINX_MODULES_DIR} ${OPENSSL_SRC_DIR} /usr/local/lib; \
    chmod -R 755 ${NGINX_SRC_DIR} ${NGINX_MODULES_DIR} ${OPENSSL_SRC_DIR} /usr/local/lib; \
    echo "/usr/local/lib" > /etc/ld.so.conf.d/global-libs.conf && ldconfig

# 下载、解压并编译ZSTD库
RUN set -eux; \
    cd /tmp; \
    wget -O zstd-${ZSTD_VERSION}.tar.gz https://github.com/facebook/zstd/archive/refs/tags/v${ZSTD_VERSION}.tar.gz; \
    tar -zxf zstd-${ZSTD_VERSION}.tar.gz; \
    cd zstd-${ZSTD_VERSION}; \
    make clean; \
    make -j$(nproc); \
    make PREFIX=/usr/local install; \
    ldconfig; \
    rm -rf /tmp/zstd-${ZSTD_VERSION} /tmp/zstd-${ZSTD_VERSION}.tar.gz

# 下载并解压NJS模块
RUN set -eux; \
    NJS_TAR="${NGINX_SRC_DIR}/njs-${NJS_VERSION}.tar.gz"; \
    wget -O ${NJS_TAR} https://github.com/nginx/njs/archive/refs/tags/${NJS_VERSION}.tar.gz; \
    tar -zxf ${NJS_TAR} -C ${NGINX_MODULES_DIR}; \
    mv ${NGINX_MODULES_DIR}/njs-${NJS_VERSION} ${NGINX_MODULES_DIR}/njs; \
    rm -f ${NJS_TAR}

# 下载、解压并安装LuaJIT
RUN set -eux; \
    LUAJIT_TAR="LuaJIT-${LUAJIT_VERSION}.tar.gz"; \
    LUAJIT_URL="https://github.com/openresty/luajit2/archive/refs/tags/v${LUAJIT_VERSION}.tar.gz"; \
    wget -O ${NGINX_SRC_DIR}/${LUAJIT_TAR} ${LUAJIT_URL}; \
    tar -zxf ${NGINX_SRC_DIR}/${LUAJIT_TAR} -C ${NGINX_MODULES_DIR}; \
    mv ${NGINX_MODULES_DIR}/luajit2-${LUAJIT_VERSION} ${NGINX_MODULES_DIR}/luajit; \
    cd ${NGINX_MODULES_DIR}/luajit; \
    make PREFIX=/usr/local install; \
    ldconfig; \
    rm -rf ${NGINX_SRC_DIR}/${LUAJIT_TAR}

# 下载、解压并编译PCRE2库
RUN set -eux; \
    cd /tmp; \
    wget -O pcre2-${PCRE2_VERSION}.tar.gz https://github.com/PCRE2Project/pcre2/releases/download/pcre2-${PCRE2_VERSION}/pcre2-${PCRE2_VERSION}.tar.gz; \
    tar -zxf pcre2-${PCRE2_VERSION}.tar.gz; \
    cd pcre2-${PCRE2_VERSION}; \
    ./configure --prefix=/usr/local --enable-jit --enable-pcre2-16 --enable-pcre2-32 --enable-unicode --with-pic; \
    make -j$(nproc); \
    make install; \
    ldconfig; \
    rm -rf /tmp/pcre2-${PCRE2_VERSION} /tmp/pcre2-${PCRE2_VERSION}.tar.gz

# 下载、解压并编译Jemalloc库
RUN set -eux; \
    cd /tmp; \
    wget -O jemalloc-${JEMALLOC_VERSION}.tar.gz https://github.com/jemalloc/jemalloc/archive/refs/tags/${JEMALLOC_VERSION}.tar.gz; \
    tar -zxf jemalloc-${JEMALLOC_VERSION}.tar.gz; \
    cd jemalloc-${JEMALLOC_VERSION}; \
    ./autogen.sh; \
    ./configure --prefix=/usr/local --with-pic --disable-initial-exec-tls; \
    make -j$(nproc); \
    make install; \
    ldconfig; \
    rm -rf /tmp/jemalloc-${JEMALLOC_VERSION} /tmp/jemalloc-${JEMALLOC_VERSION}.tar.gz

# 下载、编译并部署QuickJS引擎
RUN set -eux; \
    git clone https://github.com/bellard/quickjs ${NGINX_MODULES_DIR}/quickjs; \
    cd ${NGINX_MODULES_DIR}/quickjs; \
    make libquickjs.a
    
# 下载、编译并部署lua modules
RUN set -eux; \
    git clone https://github.com/openresty/lua-resty-core.git ${NGINX_MODULES_DIR}/lua-resty-core; \
    cd ${NGINX_MODULES_DIR}/lua-resty-core; \
    make install LUA_LIB_DIR=${LUAJIT_LIB}

RUN set -eux; \
    git clone https://github.com/openresty/lua-resty-lrucache.git ${NGINX_MODULES_DIR}/lua-resty-lrucache; \
    cd ${NGINX_MODULES_DIR}/lua-resty-lrucache; \
    make install LUA_LIB_DIR=${LUAJIT_LIB}

RUN set -eux; \
    git clone https://github.com/openresty/lua-resty-limit-traffic.git ${NGINX_MODULES_DIR}/lua-resty-limit-traffic; \
    cd ${NGINX_MODULES_DIR}/lua-resty-limit-traffic; \
    make install LUA_LIB_DIR=${LUAJIT_LIB}

RUN set -eux; \
    git clone https://github.com/openresty/lua-resty-upstream-healthcheck.git ${NGINX_MODULES_DIR}/lua-resty-upstream-healthcheck; \
    cd ${NGINX_MODULES_DIR}/lua-resty-upstream-healthcheck; \
    make install LUA_LIB_DIR=${LUAJIT_LIB}

RUN set -eux; \
    git clone https://github.com/openresty/lua-resty-mysql.git ${NGINX_MODULES_DIR}/lua-resty-mysql; \
    cd ${NGINX_MODULES_DIR}/lua-resty-mysql; \
    make install LUA_LIB_DIR=${LUAJIT_LIB}

RUN set -eux; \
    git clone https://github.com/openresty/lua-resty-redis.git ${NGINX_MODULES_DIR}/lua-resty-redis; \
    cd ${NGINX_MODULES_DIR}/lua-resty-redis; \
    make install LUA_LIB_DIR=${LUAJIT_LIB}

RUN set -eux; \
    git clone https://github.com/ledgetech/lua-resty-http.git ${NGINX_MODULES_DIR}/lua-resty-http; \
    cd ${NGINX_MODULES_DIR}/lua-resty-http; \
    make install LUA_LIB_DIR=${LUAJIT_LIB}

RUN set -eux; \
    git clone https://github.com/openresty/lua-resty-string.git ${NGINX_MODULES_DIR}/lua-resty-string; \
    cd ${NGINX_MODULES_DIR}/lua-resty-string; \
    make install LUA_LIB_DIR=${LUAJIT_LIB}

RUN set -eux; \
    git clone https://github.com/openresty/lua-cjson.git ${NGINX_MODULES_DIR}/lua-cjson; \
    cd ${NGINX_MODULES_DIR}/lua-cjson; \
    make PREFIX=/usr/local \
        LUA_INCLUDE_DIR=/usr/local/include/luajit-2.1; \
    make install LUA_LIB_DIR=${LUAJIT_LIB}

# 下载并编译OpenSSL
RUN set -eux; \
    OPENSSL_URL="https://github.com/openssl/openssl/releases/download/openssl-${OPENSSL_VERSION}/openssl-${OPENSSL_VERSION}.tar.gz"; \
    wget -O /usr/src/openssl-${OPENSSL_VERSION}.tar.gz ${OPENSSL_URL}; \
    tar -zxf /usr/src/openssl-${OPENSSL_VERSION}.tar.gz -C ${OPENSSL_SRC_DIR} --strip-components=1; \
    rm -f /usr/src/openssl-${OPENSSL_VERSION}.tar.gz; \
    cd ${OPENSSL_SRC_DIR}; \
    ./Configure no-shared zlib -O3 enable-tls1_3 enable-ktls enable-quic linux-x86_64; \
    make -j$(nproc)

# 下载并解压Nginx主源码包
RUN set -eux; \
    wget -O ${NGINX_SRC_DIR}/nginx-${NGINX_VERSION}.tar.gz https://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz; \
    tar -zxf ${NGINX_SRC_DIR}/nginx-${NGINX_VERSION}.tar.gz -C ${NGINX_SRC_DIR}/src --strip-components=1; \
    rm -f ${NGINX_SRC_DIR}/nginx-${NGINX_VERSION}.tar.gz

# 下载并解压nginx-module-vts源码包
RUN set -eux; \
    wget -O ${NGINX_MODULES_DIR}/nginx-module-vts-${VTS_VERSION}.tar.gz https://github.com/vozlt/nginx-module-vts/archive/refs/tags/v${VTS_VERSION}.tar.gz; \
    mkdir -p ${NGINX_MODULES_DIR}/nginx-module-vts && tar -zxf ${NGINX_MODULES_DIR}/nginx-module-vts-${VTS_VERSION}.tar.gz -C ${NGINX_MODULES_DIR}/nginx-module-vts --strip-components=1; \
    rm -f ${NGINX_MODULES_DIR}/nginx-module-vts-${VTS_VERSION}.tar.gz

# 下载并解压ngx_cache_purge源码包
RUN set -eux; \
    wget -O ${NGINX_MODULES_DIR}/ngx_cache_purge-${CACHE_PURGE}.tar.gz https://github.com/nginx-modules/ngx_cache_purge/archive/refs/tags/${CACHE_PURGE}.tar.gz; \
    mkdir -p ${NGINX_MODULES_DIR}/ngx_cache_purge && tar -zxf ${NGINX_MODULES_DIR}/ngx_cache_purge-${CACHE_PURGE}.tar.gz -C ${NGINX_MODULES_DIR}/ngx_cache_purge --strip-components=1; \
    rm -f ${NGINX_MODULES_DIR}/ngx_cache_purge-${CACHE_PURGE}.tar.gz

# 下载并应用TLS动态记录补丁
RUN set -eux; \
    wget -O ${NGINX_SRC_DIR}/dynamic_tls_records.patch https://raw.githubusercontent.com/nginx-modules/ngx_http_tls_dyn_size/master/${NGX_TLS_DYN_SIZE}; \
    cd ${NGINX_SRC_DIR}/src && patch -p1 < ${NGINX_SRC_DIR}/dynamic_tls_records.patch; \
    rm -f ${NGINX_SRC_DIR}/dynamic_tls_records.patch

# 下载并应用upstream_check模块补丁
RUN set -eux; \
    cd ${NGINX_SRC_DIR}/src; \
    wget -O upstream_check.patch https://raw.githubusercontent.com/yaoweibin/nginx_upstream_check_module/master/check_1.30.4+.patch; \
    patch -p1 < upstream_check.patch || echo "upstream_check补丁适配警告"; \
    rm -f upstream_check.patch

# 批量克隆Nginx第三方模块，初始化子模块并清理缓存
RUN set -eux; \
    git_clone() { \
        local repo_url="$1"; local target_dir="$2"; local branch="$3"; \
        git clone --depth 1 --branch "${branch}" "${repo_url}" "${target_dir}" || git clone --depth 1 --branch "${branch}" "${repo_url}" "${target_dir}"; \
    }; \
    git_clone https://github.com/vision5/ngx_devel_kit.git ${NGINX_MODULES_DIR}/ngx_devel_kit master; \
    git_clone https://github.com/Lax/traffic-accounting-nginx-module.git ${NGINX_MODULES_DIR}/traffic-accounting master; \
    git_clone https://github.com/openresty/array-var-nginx-module.git ${NGINX_MODULES_DIR}/array-var master; \
    git_clone https://github.com/google/ngx_brotli.git ${NGINX_MODULES_DIR}/ngx_brotli master; \
    git_clone https://github.com/AirisX/nginx_cookie_flag_module.git ${NGINX_MODULES_DIR}/nginx_cookie_flag master; \
    git_clone https://github.com/arut/nginx-dav-ext-module.git ${NGINX_MODULES_DIR}/nginx-dav-ext master; \
    git_clone https://github.com/openresty/echo-nginx-module.git ${NGINX_MODULES_DIR}/echo master; \
    git_clone https://github.com/openresty/encrypted-session-nginx-module.git ${NGINX_MODULES_DIR}/encrypted-session master; \
    git_clone https://github.com/openresty/headers-more-nginx-module.git ${NGINX_MODULES_DIR}/headers-more master; \
    git_clone https://github.com/openresty/lua-nginx-module.git ${NGINX_MODULES_DIR}/lua-nginx master; \
    git_clone https://github.com/openresty/lua-upstream-nginx-module.git ${NGINX_MODULES_DIR}/lua-upstream master; \
    git_clone https://github.com/openresty/redis2-nginx-module.git ${NGINX_MODULES_DIR}/redis2 master; \
    git_clone https://github.com/openresty/set-misc-nginx-module.git ${NGINX_MODULES_DIR}/set-misc master; \
    git_clone https://github.com/aperezdc/ngx-fancyindex.git ${NGINX_MODULES_DIR}/ngx-fancyindex master; \
    git_clone https://github.com/leev/ngx_http_geoip2_module.git ${NGINX_MODULES_DIR}/ngx_http_geoip2_module master; \
    git_clone https://github.com/kjdev/nginx-keyval.git ${NGINX_MODULES_DIR}/nginx-keyval main; \
    git_clone https://github.com/nginx-modules/nginx-log-zmq.git ${NGINX_MODULES_DIR}/nginx-log-zmq master; \
    git_clone https://github.com/nbs-system/naxsi.git ${NGINX_MODULES_DIR}/naxsi master; \
    git_clone https://github.com/slact/nchan.git ${NGINX_MODULES_DIR}/nchan master; \
    git_clone https://github.com/fdintino/nginx-upload-module.git ${NGINX_MODULES_DIR}/nginx-upload master; \
    git_clone https://github.com/masterzen/nginx-upload-progress-module.git ${NGINX_MODULES_DIR}/nginx-upload-progress master; \
    git_clone https://github.com/HanadaLee/ngx_http_zstd_module.git ${NGINX_MODULES_DIR}/zstd-nginx master; \
    git_clone https://github.com/arut/nginx-rtmp-module.git ${NGINX_MODULES_DIR}/nginx-rtmp master; \
    git_clone https://github.com/HanadaLee/ngx_http_upstream_check_module.git ${NGINX_MODULES_DIR}/ngx_upstream_check master; \
    cd ${NGINX_MODULES_DIR}/ngx_brotli && git submodule update --init;

# 配置、编译并安装Nginx
WORKDIR ${NGINX_SRC_DIR}/src
RUN set -eux; \
./configure \
  --prefix=/var/lib/nginx \
  --sbin-path=/usr/sbin/nginx \
  --modules-path=/usr/lib/nginx/modules \
  --conf-path=/etc/nginx/nginx.conf \
  --error-log-path=/var/log/nginx/error.log \
  --http-log-path=/var/log/nginx/access.log \
  --pid-path=/run/nginx/nginx.pid \
  --lock-path=/run/nginx/nginx.lock \
  --http-client-body-temp-path=/var/lib/nginx/tmp/client_body \
  --http-proxy-temp-path=/var/lib/nginx/tmp/proxy \
  --http-fastcgi-temp-path=/var/lib/nginx/tmp/fastcgi \
  --http-uwsgi-temp-path=/var/lib/nginx/tmp/uwsgi \
  --http-scgi-temp-path=/var/lib/nginx/tmp/scgi \
  --with-perl_modules_path=/usr/lib/perl5/vendor_perl \
  --user=nginx \
  --group=nginx \
  --with-threads \
  --with-control-api \
  --with-file-aio \
  --with-http_ssl_module \
  --with-http_v2_module \
  --with-http_v3_module \
  --with-http_realip_module \
  --with-http_addition_module \
  --with-http_xslt_module=dynamic \
  --with-http_image_filter_module=dynamic \
  --with-http_geoip_module=dynamic \
  --with-http_sub_module \
  --with-http_dav_module \
  --with-http_flv_module \
  --with-http_mp4_module \
  --with-http_gunzip_module \
  --with-http_gzip_static_module \
  --with-http_auth_request_module \
  --with-http_random_index_module \
  --with-http_secure_link_module \
  --with-http_degradation_module \
  --with-http_slice_module \
  --with-http_stub_status_module \
  --with-http_perl_module=dynamic \
  --with-mail=dynamic \
  --with-mail_ssl_module \
  --with-stream=dynamic \
  --with-stream_ssl_module \
  --with-stream_realip_module \
  --with-stream_geoip_module=dynamic \
  --with-stream_ssl_preread_module \
  --with-cc-opt="${CFLAGS} -I${LUAJIT_INC} -I${NGINX_MODULES_DIR}/quickjs -I${OPENSSL_SRC_DIR}/include -I/usr/local/include -I/usr/include" \
  --with-ld-opt="${LDFLAGS} -L${OPENSSL_SRC_DIR} -L${NGINX_MODULES_DIR}/quickjs -L/usr/local/lib -Wl,-rpath,/usr/local/lib -lzstd -lquickjs -lssl -lcrypto -lz -lpcre2-8 -ljemalloc" \
  --add-dynamic-module=${NGINX_MODULES_DIR}/njs/nginx \
  --add-dynamic-module=${NGINX_MODULES_DIR}/ngx_devel_kit \
  --add-dynamic-module=${NGINX_MODULES_DIR}/nginx-module-vts \
  --add-dynamic-module=${NGINX_MODULES_DIR}/ngx_cache_purge \
  --add-dynamic-module=${NGINX_MODULES_DIR}/traffic-accounting \
  --add-dynamic-module=${NGINX_MODULES_DIR}/array-var \
  --add-dynamic-module=${NGINX_MODULES_DIR}/ngx_brotli \
  --add-dynamic-module=${NGINX_MODULES_DIR}/nginx_cookie_flag \
  --add-dynamic-module=${NGINX_MODULES_DIR}/nginx-dav-ext \
  --add-dynamic-module=${NGINX_MODULES_DIR}/echo \
  --add-dynamic-module=${NGINX_MODULES_DIR}/encrypted-session \
  --add-dynamic-module=${NGINX_MODULES_DIR}/ngx-fancyindex \
  --add-dynamic-module=${NGINX_MODULES_DIR}/ngx_http_geoip2_module \
  --add-dynamic-module=${NGINX_MODULES_DIR}/headers-more \
  --add-dynamic-module=${NGINX_MODULES_DIR}/nginx-keyval \
  --add-dynamic-module=${NGINX_MODULES_DIR}/nginx-log-zmq \
  --add-dynamic-module=${NGINX_MODULES_DIR}/lua-nginx \
  --add-dynamic-module=${NGINX_MODULES_DIR}/lua-upstream \
  --add-dynamic-module=${NGINX_MODULES_DIR}/naxsi/naxsi_src \
  --add-dynamic-module=${NGINX_MODULES_DIR}/nchan \
  --add-dynamic-module=${NGINX_MODULES_DIR}/redis2 \
  --add-dynamic-module=${NGINX_MODULES_DIR}/set-misc \
  --add-dynamic-module=${NGINX_MODULES_DIR}/nginx-upload \
  --add-dynamic-module=${NGINX_MODULES_DIR}/nginx-upload-progress \
  --add-dynamic-module=${NGINX_MODULES_DIR}/zstd-nginx \
  --add-dynamic-module=${NGINX_MODULES_DIR}/nginx-rtmp \
  --add-dynamic-module=${NGINX_MODULES_DIR}/ngx_upstream_check; \
make -j$(nproc); \
make install; \
/usr/sbin/nginx -V; \
make clean && rm -rf /etc/nginx/modules-enabled/* ${OPENSSL_SRC_DIR}; \
strip -s /usr/sbin/nginx && strip -s /usr/lib/nginx/modules/*.so \
&& strip -s /usr/local/lib/*.so \
&& find /usr/lib /usr/local/lib -name "*.a" -delete \
&& find /usr/lib /usr/local/lib -name "*.la" -delete; \
cd /etc/nginx/modules-available \
&& for module in /usr/lib/nginx/modules/*.so; do \
  module_name=$(basename $module .so); \
  echo "load_module $module;" >$module_name.load; \
done

# 运行阶段：构建Nginx运行镜像
FROM debian:bookworm-slim AS nginx-run
ARG NGINX_VERSION
ARG OPENSSL_VERSION

# 设置镜像标签信息
LABEL maintainer="liubei66 <1967780821@qq.com>"
LABEL description="Nginx ${NGINX_VERSION} with OpenSSL ${OPENSSL_VERSION} + custom modules + PCRE2 JIT + Jemalloc + kTLS"



# 复制编译产物至运行镜像
COPY --from=nginx-build /usr/sbin/nginx /usr/sbin/nginx
COPY --from=nginx-build /usr/lib/nginx /usr/lib/nginx
COPY --from=nginx-build /etc/nginx /etc/nginx
COPY --from=nginx-build /usr/local/lib /usr/local/lib
COPY --from=nginx-build /usr/local/share/lua /usr/local/share/lua

COPY docker-entrypoint.d /docker-entrypoint.d
COPY docker-entrypoint.sh /docker-entrypoint.sh



# 安装运行依赖，创建运行用户及目录
RUN set -eux; \
    apt-get update && \
    apt-get install -y --no-install-recommends ca-certificates libzmq5 \
        curl iproute2 procps lsof dnsutils net-tools less jq iputils-ping \
        vim wget htop tcpdump strace telnet gettext-base tini; \
    sed -i 's/mouse=a/mouse-=a/g' /usr/share/vim/vim90/defaults.vim; \
    rm -f /usr/lib/apt/sources.list.d/*; \
    rm -f /etc/apt/sources.list.d/*; \
    printf '%s\n' \
        'deb https://mirrors.cernet.edu.cn/debian bookworm main contrib non-free non-free-firmware' \
        'deb https://mirrors.cernet.edu.cn/debian bookworm-updates main contrib non-free non-free-firmware' \
        'deb https://mirrors.cernet.edu.cn/debian bookworm-backports main contrib non-free non-free-firmware' \
        'deb https://mirrors.cernet.edu.cn/debian-security bookworm-security main contrib non-free non-free-firmware' \
        > /etc/apt/sources.list; \
    rm -rf /var/lib/apt/lists/* ; \
    mkdir -p /var/lib/nginx/tmp/client_body /var/lib/nginx/tmp/proxy /var/lib/nginx/tmp/fastcgi /var/lib/nginx/tmp/uwsgi /var/lib/nginx/tmp/scgi /run/nginx /etc/nginx/conf.d /var/log/nginx /docker-entrypoint.d; \
    groupadd -r nginx && useradd -r -g nginx -s /sbin/nologin -d /var/lib/nginx nginx; \
    chown -R nginx:nginx /var/lib/nginx /run/nginx /var/log/nginx; \
    chmod -R 755 /var/lib/nginx /run/nginx /var/log/nginx; \
    chmod +x /docker-entrypoint.sh && \
    chmod +x /docker-entrypoint.d/*.sh; \
    ln -sf /dev/stdout /var/log/nginx/access.log && \
    ln -sf /dev/stderr /var/log/nginx/error.log

# 暴露服务端口
EXPOSE 80 443 443/udp

ENTRYPOINT ["tini", "--"]

STOPSIGNAL SIGQUIT

CMD ["/docker-entrypoint.sh", "nginx", "-g", "daemon off;"]
