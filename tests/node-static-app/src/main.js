// lint.yml looks for the baked value in the built bundle.
document.getElementById("app").textContent = `baked-${import.meta.env.VITE_CHECK}`;
