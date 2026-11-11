export default function Loading() {
  return (
    <div className="pane loading" aria-busy="true">
      <div className="content" aria-hidden="true">
        <div className="placeholder title-placeholder" />
        <div className="placeholder panel-placeholder" />
        <div className="placeholder row-placeholder" />
      </div>
    </div>
  );
}
