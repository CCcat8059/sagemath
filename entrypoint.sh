#!/bin/bash
sudo mkdir -p /home/sage/.jupyter/lab/user-settings
sudo mkdir -p /home/sage/.jupyter/lab/workspaces
sudo chown -R sage:sage /home/sage/.jupyter
exec jupyter lab --ip=0.0.0.0 --port=8888 --no-browser --NotebookApp.token=''
