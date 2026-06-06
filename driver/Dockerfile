FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y \
    build-essential \
    autoconf \
    automake \
    libtool \
    libtool-bin \
    pkg-config \
    libcups2-dev \
    libcupsimage2-dev \
    libxml2-dev \
    cups \
    && rm -rf /var/lib/apt/lists/*

COPY cnijfilter2-source-5.90-1 /build/cnijfilter2-source-5.90-1
WORKDIR /build/cnijfilter2-source-5.90-1

RUN cd tocnpwg && \
    ./autogen.sh --prefix=/usr/local && \
    make && make install && \
    cd ..

RUN cd tocanonij && \
    ./autogen.sh --prefix=/usr/local && \
    make && make install && \
    cd ..

RUN cd rastertocanonij && \
    ./autogen.sh --prefix=/usr --enable-progpath=/usr/local/bin && \
    make && make install && \
    cd ..

RUN cd cmdtocanonij3 && \
    ./autogen.sh --prefix=/usr --datadir=/usr/local/share \
    LDFLAGS="-L/build/cnijfilter2-source-5.90-1/com/libs_bin64" && \
    make && make install && \
    cd ..

RUN cp com/libs_bin64/libcnbpcnclapicom2.so.5.0.0 /usr/lib/x86_64-linux-gnu/ && \
    ln -sf libcnbpcnclapicom2.so.5.0.0 /usr/lib/x86_64-linux-gnu/libcnbpcnclapicom2.so && \
    cp com/libs_bin64/libcnbpnet20.so.1.0.0 /usr/lib/x86_64-linux-gnu/ && \
    ln -sf libcnbpnet20.so.1.0.0 /usr/lib/x86_64-linux-gnu/libcnbpnet20.so && \
    cp com/libs_bin64/libcnbpnet30.so.1.0.0 /usr/lib/x86_64-linux-gnu/ && \
    ln -sf libcnbpnet30.so.1.0.0 /usr/lib/x86_64-linux-gnu/libcnbpnet30.so && \
    cp com/libs_bin64/libcnnet2.so.1.2.4 /usr/lib/x86_64-linux-gnu/ && \
    ln -sf libcnnet2.so.1.2.4 /usr/lib/x86_64-linux-gnu/libcnnet2.so && \
    ldconfig

RUN mkdir -p /usr/share/cups/model && \
    cp ppd/canongm2000.ppd /usr/share/cups/model/

RUN cp /usr/local/bin/tocnpwg /usr/lib/cups/filter/ && \
    cp /usr/local/bin/tocanonij /usr/lib/cups/filter/ && \
    cp /usr/lib/x86_64-linux-gnu/libcnbpcnclapicom2.so /usr/lib/cups/filter/

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
