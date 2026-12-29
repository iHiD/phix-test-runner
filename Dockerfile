FROM ubuntu:26.04@sha256:f3d28607ddd78734bb7f71f117f3c6706c666b8b76cbff7c9ff6e5718d46ff64

ARG PHIX_VERSION=1.0.5a

RUN apt-get update && apt-get install --yes --no-install-recommends ca-certificates wget unzip patch

RUN zipname="phix.${PHIX_VERSION}.zip" && \
    wget "https://phix.x10.mx/p64" && \
    wget "https://phix.x10.mx/${zipname}" && \
    mv p64 p && \
    chmod 777 p && \
    mv p /usr/local/bin/p && \
    unzip "${zipname}" -d /usr/local/phix && \
    rm "${zipname}" && \
    mv /usr/local/phix/builtins /usr/local/bin/builtins && \
    cd /usr/local/bin && \
    find "/usr/local/phix" -type f -executable -exec ln -s {} \;

# Rebuilds p with program/phix-1.0.5a-worlds.patch, which bin/run-program.sh needs to
# trace a program's lines. The zip holds the compiler's source, and p compiles itself
# (with -c p) from a folder that holds p, its source and the builtins it uses.
# The rebuild writes the new compiler to pnew, then has pnew build itself again as pnew2,
# and ends with a check that the two are the same. It leaves p as it was, so pnew2 is installed.
COPY program/phix-1.0.5a-worlds.patch /tmp/
RUN cp -r /usr/local/bin/builtins /usr/local/phix/builtins && \
    cp /usr/local/bin/p /usr/local/phix/p && \
    cd /usr/local/phix && \
    patch -p1 < /tmp/phix-1.0.5a-worlds.patch && \
    { ./p -c -nopause p < /dev/null > /tmp/rebuild.log 2>&1 || true; } && \
    grep -q "verifying pnew==pnew2 OK" /tmp/rebuild.log && \
    mv /usr/local/phix/pnew2 /usr/local/bin/p && \
    rm /usr/local/phix/p /usr/local/phix/pnew && \
    rm -r /usr/local/bin/builtins && \
    mv /usr/local/phix/builtins /usr/local/bin/builtins && \
    rm /tmp/phix-1.0.5a-worlds.patch /tmp/rebuild.log

RUN apt-get purge --auto-remove --yes ca-certificates wget unzip patch && apt-get clean && rm -rf /var/lib/apt/lists/*

RUN p --version

WORKDIR /opt/test-runner
COPY . .
ENTRYPOINT ["/opt/test-runner/bin/run.sh"]
