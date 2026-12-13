# Sourced by kvmd-trial.sh and kvmd-extras.sh (needs $REPO): the pod's kvmd platform files.
install_pod_files() {
	install -m 644 "$REPO/kvmd/main.yaml" /usr/lib/kvmd/main.yaml
	install -m 755 "$REPO/kvmd/pod-throttled.sh" "$REPO/kvmd/pod-ustreamer.sh" \
		"$REPO/kvmd/pod-mode-watch.sh" /usr/lib/kvmd/
	# hdmi-setup.sh belongs to the SolsticeKVM base; refresh it so it follows the source resolution.
	if [ -d /usr/local/lib/solsticekvm ]; then
		install -m 644 "$REPO/capture/hdmi-setup.sh" /usr/local/lib/solsticekvm/hdmi-setup.sh
		[ ! -e /usr/local/lib/solsticekvm/capture-health.sh ] ||
			install -m 644 "$REPO/health/capture-health.sh" /usr/local/lib/solsticekvm/capture-health.sh
	fi
	install -m 644 "$REPO/kvmd/units/solsticekvm-mode-watch.service" /etc/systemd/system/
	systemctl daemon-reload
	systemctl enable solsticekvm-mode-watch.service
}
