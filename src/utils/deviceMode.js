export const DEVICE_MODE_KEY = 'studio-device-mode';
export const NOTCH_FEATURES_KEY = 'studio-show-notch-features';

export function parseDeviceModeState(rawMode, rawShowNotch) {
  if (rawMode === 'touchbar') {
    return {
      deviceMode: 'touchbar',
      showNotchFeatures: rawShowNotch === 'on',
      hasChosenDevice: true,
    };
  }
  if (rawMode === 'notch') {
    return {
      deviceMode: 'notch',
      showNotchFeatures: rawShowNotch !== 'off',
      hasChosenDevice: true,
    };
  }
  return {
    deviceMode: 'notch',
    showNotchFeatures: rawShowNotch !== 'off',
    hasChosenDevice: false,
  };
}

// Output routing can change independently of the user's preferred layout.
export function previewSurface({native, simulator, mode, deviceMode}) {
  if (!native) return deviceMode;
  if (!simulator) return 'touchbar';
  return mode === 'notch' ? 'notch' : 'floating';
}

export function selectDeviceMode(nextMode) {
  if (nextMode === 'touchbar') {
    return {
      deviceMode: 'touchbar',
      showNotchFeatures: false,
      hasChosenDevice: true,
    };
  }
  return {
    deviceMode: 'notch',
    showNotchFeatures: true,
    hasChosenDevice: true,
  };
}
