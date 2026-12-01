FROM sagemath/sagemath:latest

USER root
RUN apt-get update
RUN apt-get install -y software-properties-common
RUN apt-get install -y git
RUN apt-get install -y curl
RUN apt-get install -y wget
RUN apt-get install -y bat
RUN apt-get install -y unzip
RUN apt-get install -y netcat-openbsd

# fish install
RUN add-apt-repository ppa:fish-shell/release-4
RUN apt-get install -y fish
RUN apt-get clean
RUN rm -rf /var/lib/apt/lists/*

# python env
COPY requirements.txt /tmp/requirements.txt
RUN sage -pip install -r /tmp/requirements.txt
RUN ln -sfn $(ls -d /home/sage/sage/local/var/lib/sage/venv-python*/) /home/sage/sage/local/var/lib/sage/venv
COPY activate.fish /home/sage/sage/local/var/lib/sage/venv/bin/activate.fish

RUN usermod -s /bin/fish sage

# config and theme
USER sage
RUN curl -s https://ohmyposh.dev/install.sh | bash -s
COPY cccat.omp.json /home/sage/
COPY config.fish /home/sage/.config/fish/config.fish
RUN mkdir -p /home/sage/.jupyter && sudo chown -R sage:sage \
    /home/sage/cccat.omp.json \
    /home/sage/.config \
    /home/sage/.jupyter
ENV SHELL=/bin/fish \
    JUPYTER_CONFIG_DIR=/home/sage/.jupyter
WORKDIR $HOME/code

COPY entrypoint.sh /home/sage/
RUN sudo chmod +x /home/sage/entrypoint.sh

# opencode
RUN curl -fsSL https://opencode.ai/install | bash

EXPOSE 8888
CMD ["/home/sage/entrypoint.sh"]
