import {useMemo} from 'react';
import { RuntimePermissionsContext } from './runtimePermissionsContext';

export function RuntimePermissionsProvider({ accessibilityAccess, eventPostingAllowed, native, keepControlStrip = false, updateKeepControlStrip, controlStripBusy = false, layoutCapacity = null, systemMonitorPreviews = [], activeStudioGroupPath = [], activeRuntimeProfile = null, activeRuntimeResolvePage = null, activeRuntimeEnabled = false, previewScalePercent = 100, updatePreviewScalePercent, children }) {
  const value = useMemo(() => ({accessibilityAccess, eventPostingAllowed, native, keepControlStrip, updateKeepControlStrip, controlStripBusy, layoutCapacity, systemMonitorPreviews, activeStudioGroupPath, activeRuntimeProfile, activeRuntimeResolvePage, activeRuntimeEnabled, previewScalePercent, updatePreviewScalePercent}), [accessibilityAccess, eventPostingAllowed, native, keepControlStrip, updateKeepControlStrip, controlStripBusy, layoutCapacity, systemMonitorPreviews, activeStudioGroupPath, activeRuntimeProfile, activeRuntimeResolvePage, activeRuntimeEnabled, previewScalePercent, updatePreviewScalePercent]);
  return (
    <RuntimePermissionsContext.Provider value={value}>
      {children}
    </RuntimePermissionsContext.Provider>
  );
}
