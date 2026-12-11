{...}: {
  name = "math_practice";
  backup = {
    enable = true;
    kubernetes = {
      namespace = "math-practice";
      deployments = ["math-practice"];
      pvcs = ["math-practice-data"];
    };
  };
}
