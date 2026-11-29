import styles from "./feedback.module.css";

export default function LoadingScreen({ label = "Loading page…" }: { label?: string }) {
  return <div className={styles.panel}>
    <p className={styles.status} role="status"><span className={styles.indicator} aria-hidden="true" />{label}</p>
    <div className={styles.lines} aria-hidden="true"><span /><span /><span /></div>
  </div>;
}
