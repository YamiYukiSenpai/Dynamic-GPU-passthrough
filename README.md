# Dynamic GPU passthrough
Just a way to make my secondary RTX 4060 usable outside of being used by virtual machines.

> [!NOTE]
> I only tested this on my own setup with the following environment:
>
> * Garuda Linux
> * KDE Plasma
> * ASRock Radeon RX 6900 XT (primary GPU)
> * Gigabyte RTX 4060 low profile (secondary GPU)
>
> I would suggest forking this yourself and tweaking it for your own particular setup, if needed (especially the desktop environment).

## Pick a setup
Each setup lives on its own branch, with its own install instructions:

* [`one-cable-to-rule-them-all`](../../tree/one-cable-to-rule-them-all): the monitor is plugged into the NVIDIA GPU only. The desktop uses it while no VM is running, and hands it over when the VM starts.
* [`two-cables-one-monitor`](../../tree/two-cables-one-monitor): the monitor is plugged into both GPUs. The desktop never touches the NVIDIA GPU, and you switch the monitor's input when the VM starts.

## License
MIT, see [LICENSE](LICENSE)
