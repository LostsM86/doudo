from django.urls import path

from syncapi import views

urlpatterns = [
    path("healthz", views.health),
    path("v1/auth/login", views.login),
    path("v1/auth/logout", views.logout),
    path("v1/sync/push", views.push),
    path("v1/sync/pull", views.pull),
]
