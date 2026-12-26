import {Component} from 'react';

const RESET_KEYS = [
  'touchbar-studio-profiles',
  'studio-settings',
  'studio-liquid-glass',
  'studio-glass-amount',
  'mtmr-control-packs',
  'studio-shortcut-library',
];

export default class ErrorBoundary extends Component {
  state = {failed:false};
  static getDerivedStateFromError() { return {failed:true}; }

  render() {
    if (!this.state.failed) return this.props.children;
    const buttonStyle = {
      color: '#f5f7f8',
      background: '#22282d',
      border: '1px solid #3c464f',
      borderRadius: '8px',
      padding: '10px 16px',
      fontSize: '14px',
      cursor: 'pointer',
    };
    return <main role="alert" style={{maxWidth:'520px',margin:'64px auto',padding:'24px',color:'#f5f7f8',fontFamily:'-apple-system, BlinkMacSystemFont, sans-serif',lineHeight:1.5}}>
      <h1 style={{fontSize:'22px',marginBottom:'12px'}}>Studio couldn’t display this layout</h1>
      <p style={{color:'#c5ced6',marginBottom:'20px'}}>Reload to try again. Resetting clears local preview edits and appearance preferences only. Your saved Mac workspace is unchanged.</p>
      <div style={{display:'flex',gap:'12px'}}>
        <button type="button" style={{...buttonStyle,background:'#95ead4',color:'#10181a',borderColor:'#95ead4',fontWeight:600}} onClick={() => location.reload()}>Reload</button>
        <button type="button" style={buttonStyle} onClick={() => {
          if (!confirm('Clear local preview edits and preferences?')) return;
          try {
            for (const key of RESET_KEYS) localStorage.removeItem(key);
            location.reload();
          } catch { window.alert('Preview storage is unavailable.'); }
        }}>Reset local preview</button>
      </div>
    </main>;
  }
}
