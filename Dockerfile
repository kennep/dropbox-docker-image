FROM debian:trixie
LABEL org.opencontainers.image.authors="Kenneth Wang Pedersen <kenneth@wangpedersen.com>"
ARG DEBIAN_FRONTEND=noninteractive

COPY dropbox_2022.12.05_amd64.deb /tmp/dropbox.deb

# The desktop package requires the obsolete libpango1.0-0 metapackage.
# Extract only its CLI and install the runtime libraries from Trixie.
RUN dpkg-deb -x /tmp/dropbox.deb /tmp/dropbox-package \
	&& install -m 0755 /tmp/dropbox-package/usr/bin/dropbox /usr/bin/dropbox \
	&& apt-get -qqy update \
	&& apt-get -qqy install gnupg2 ca-certificates curl python3 python3-gpg \
           procps lsb-release python3-gi gir1.2-gtk-4.0 libpango-1.0-0 libpangocairo-1.0-0 libatk1.0-0t64 \
           libatomic1 mesa-libgallium libxcb-glx0 libxcb-dri2-0 libxcb-dri3-0 libxcb-present0 libxcb-sync1 libxshmfence1 libxxf86vm1 \
           expect \
	# Perform image clean up.
	&& apt-get -qqy autoclean \
	&& rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/* \
	# Create service account and set permissions.
	&& groupadd dropbox \
	&& useradd -m -d /dbox -c "Dropbox Daemon Account" -s /usr/sbin/nologin -g dropbox dropbox

# Dropbox is weird: it insists on downloading its binaries itself via 'dropbox
# start -i'. So we switch to 'dropbox' user temporarily and let it do its thing.
USER dropbox
RUN mkdir -p /dbox/.dropbox /dbox/.dropbox-dist /dbox/Dropbox /dbox/base \
	&& expect -c 'set timeout 300; spawn dropbox start -i; expect "download the proprietary daemon"; send "y\n"; expect "Done!"; exit #t1'

# Switch back to root, since the run script needs root privs to chmod to the user's preferrred UID
USER root

# Dropbox has the nasty tendency to update itself without asking. In the processs it fills the
# file system over time with rather large files written to /dbox and /tmp. The auto-update routine
# also tries to restart the dockerd process (PID 1) which causes the container to be terminated.
RUN mkdir -p /opt/dropbox \
	# Prevent dropbox to overwrite its binary
	&& mv /dbox/.dropbox-dist/dropbox-lnx* /opt/dropbox/ \
	&& mv /dbox/.dropbox-dist/dropboxd /opt/dropbox/ \
	&& mv /dbox/.dropbox-dist/VERSION /opt/dropbox/ \
	&& rm -rf /dbox/.dropbox-dist \
	&& install -dm0 /dbox/.dropbox-dist \
	# Prevent dropbox to write update files
	&& chmod u-w /dbox \
	&& chmod o-w /tmp \
	&& chmod g-w /tmp \
	# Prepare for command line wrapper
	&& mv /usr/bin/dropbox /usr/bin/dropbox-cli

# Install init script and dropbox command line wrapper
COPY run /root/
COPY dropbox /usr/bin/dropbox

# Check the CLI and downloaded daemon without linking an account.
USER dropbox
RUN dropbox-cli help >/dev/null \
    && test -x /opt/dropbox/dropboxd \
    && test -s /opt/dropbox/VERSION \
    && cat /opt/dropbox/VERSION
USER root

WORKDIR /dbox/Dropbox
EXPOSE 17500
VOLUME ["/dbox/.dropbox", "/dbox/Dropbox"]
ENTRYPOINT ["/root/run"]
