// Runs `callback` with only a fraction of the call stack left. The depth
// that fills the stack is measured first, so the tests do not depend on
// the stack size of the machine or the JavaScript engine.
export function near_stack_limit(callback) {
  let capacity = 0;
  const measure = (depth) => {
    capacity = depth;
    return measure(depth + 1) + 1;
  };
  try {
    measure(0);
  } catch (error) {
    if (!(error instanceof RangeError)) throw error;
  }
  const descend = (depth) => {
    if (depth <= 0) return [callback()];
    const result = descend(depth - 1);
    return [result[0]];
  };
  return descend(Math.floor(capacity * 0.8))[0];
}
